#include "HX711.h"
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>


// ============================================================
// ESP32-S3 (N16R8: 16MB flash, 8MB PSRAM)
//
// HX711  (pins as actually used by the code below)
// LC1 -> DATA GPIO 10 / CLK GPIO 9
// LC2 -> DATA GPIO 12 / CLK GPIO 11
// LC3 -> DATA GPIO 14 / CLK GPIO 13
//
// UART to Mega
// RX = GPIO 4
// TX = GPIO 5
//
// BLE: Nordic-UART-style service. Phone WRITES commands to RX_CHAR,
// ESP NOTIFIES replies on TX_CHAR.
//
// ------------------------------------------------------------
// FREE MODE SMOOTHNESS FIX (this version)
// handleFreeMode() used a static timer that started at 0 and kept
// its old value after FREE_STOP. When Free Mode started, the ESP
// sent DATA back-to-back (hundreds per second) until the timer
// caught up. That flooded the Mega UART, overflowed its 64-byte RX
// buffer, corrupted DATA lines and stalled the Mega step loop.
// The timer is now global, reset on FREE_READY, and never bursts.
// The smoothing itself (filter, hysteresis, ramps) runs on the Mega.
// ------------------------------------------------------------
//
// FIX (TARE / CALIBRATE ERR:HX711_NOT_READY):
// HX711::is_ready() is only true for the short window between the
// end of a conversion and the moment the data is clocked out.
// TARE now uses hx711Alive() (each channel delivered a sample in the
// last 500 ms) instead.
// ------------------------------------------------------------
//
// STORAGE: the PHONE (app) is the source of truth for saved motions.
// This sketch only holds ONE recording (recordBuffer) and ONE upload
// (playBuffer) at a time, both in PSRAM.
//
// FLOW CONTROL: GETDATA download is ACK'd packet by packet.
//   ESP  -> D,<seq>,<sample1>;<sample2>;...   (packet, then WAITS)
//   Phone-> ACK,<seq>
//   ESP  -> DATA_END,<total>
//
// BLE COMMAND PROTOCOL (phone -> ESP)
//   PING                              -> OK
//   LUT_START                         -> TARE_PENDING, TARE_DONE, ..., GRAVITY_CAL_COMPLETE
//   PATIENT_CALIBRATE                 -> PATIENT_CAL_PENDING, PATIENT_CAL_PROGRESS..., PATIENT_CALIBRATION_DONE
//   HOME                              -> OK (after Mega HOME_OK). Sets the CURRENT pose as home (no motion).
//
//   Saved gravity LUT (the phone keeps one LUT per attachment, e.g. ARM / LEG):
//   LUT_INFO                          -> LUT_INFO,<valid 0|1>,<size>,<step>,<limit>,<patientCal 0|1>
//   LUT_GET,<start>,<count>           -> LUT_ROWS,<start>,<count>,<lc1>,<lc2>,<lc3>,...  (count <= 5)
//   LUT_LOAD_BEGIN                    -> TARE_PENDING, TARE_DONE, LUT_LOAD_READY  (robot at HOME, no patient)
//   LUT_ROWS,<start>,<count>,<v...>   -> LUT_ROWS_OK,<start>,<count>
//   LUT_LOAD_END                      -> LUT_LOADED  (or ERR:LUT_INCOMPLETE)
//
//   Positioning (motors drive to a pose, relayed to the Mega):
//   MOVE_HOME                         -> MOVE_STARTED, MOVE_DONE   (back to the HOME pose, steps 0,0,0)
//   MOVE_XYZ,<x>,<y>,<z>              -> MOVE_STARTED, MOVE_DONE   (absolute cm, HOME = 30,0,0)
//   MOVE_STOP                         -> MOVE_STOPPED
//   RECORD_CONFIG,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<speed>
//   SPEED,<factor>
//   RECORD / STOP / GETDATA / ACK,<seq> / CLEARRECORD
//   UPLOAD_BEGIN,<count> / U,<sample>[;<sample>...] / UPLOAD_END
//   PLAYUPLOADED:<mode>,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<speed>,<sets>,<reps>,<rest>
//   CLEAR
//   FREE,<M1_FWD>,<M1_BWD>,<M2_FWD>,<M2_BWD>,<M3_FWD>,<M3_BWD>,<mode>,<xLimitCm>,<yLimitCm>,<zLimitCm>
//   FREE_STOP
//   STRENGTH_START / STRENGTH_STOP
//   ELASTIC,<initialKg>,<incrementKgPer100Steps> / ELASTIC_STOP
//   TRAJ_BEGIN / TRAJ_POINT,x,y,z / TRAJ_CONFIG,... / TRAJ_RUN / TRAJ_STOP
//   ANKLE_START,<deg>,<sets>,<reps>,<rest> / ANKLE_STOP
//   MFREE_SPEED,<0.5..20> / MFREE_BEGIN,six thresholds[,speed] / MFREE_POINT / MFREE_END / MFREE_STOP
//
// Sample encoding (both GETDATA and UPLOAD):  w1,w2,w3,p1,p2,p3
// ============================================================

// Set to 1 only while debugging compensation. Prints a large block
// every 250 ms from inside getCompensatedWeights().
#define COMP_DEBUG 0


// ================= HX711 =================

HX711 scale1;
HX711 scale2;
HX711 scale3;

uint8_t dataPin1  = 10, clockPin1 = 9;
uint8_t dataPin2  = 12, clockPin2 = 11;
uint8_t dataPin3  = 14, clockPin3 = 13;

float calibration_factor1 = 49093.8;
float calibration_factor2 = 60994.0;
float calibration_factor3 = 22164.0;

float weight1 = 0, weight2 = 0, weight3 = 0;

// Time (millis) of the last successful sample from each HX711.
unsigned long lastReadMs[3] = {0, 0, 0};
const unsigned long HX711_ALIVE_TIMEOUT_MS = 500;

bool hx711Alive()
{
  unsigned long now = millis();
  for (int i = 0; i < 3; i++)
  {
    if (lastReadMs[i] == 0) return false;
    if (now - lastReadMs[i] > HX711_ALIVE_TIMEOUT_MS) return false;
  }
  return true;
}

// ================= POSITION-BASED GRAVITY LUT =================
// 161 positions: +2000, +1975, ... 0, ... -1975, -2000.
#define GRAVITY_LUT_SIZE 161
#define GRAVITY_LUT_STEP 25
#define GRAVITY_LUT_LIMIT 2000

float gravityLUT[GRAVITY_LUT_SIZE][3] = {{0}};
bool gravityLUTCaptured[GRAVITY_LUT_SIZE] = {false};
bool gravityLUTValid = false;
bool gravityLUTRecording = false;
bool gravityLUTLoading = false;      // phone is uploading a saved LUT

// A tare is always done in loop() context, at HOME, with no patient
// attached. Recording and loading a LUT both start with one so that a
// saved LUT stays valid after a power cycle.
enum TarePurpose { TARE_NONE, TARE_FOR_RECORD, TARE_FOR_LOAD };
TarePurpose pendingTare = TARE_NONE;

// Max rows per LUT_ROWS line. 5 rows x 3 values stays well under the
// smallest BLE MTU we support (185 bytes).
const int LUT_TRANSFER_MAX_ROWS = 5;
// Sanity bound for one LUT value in kg; anything larger is rejected.
const float LUT_VALUE_ABS_MAX = 500.0f;
int gravityLUTCapturedCount = 0;
bool gravityLUTCompletionPending = false;

bool gravityCapturePending = false;
long gravityCapturePosition = 0;
unsigned long gravityCaptureStartedMs = 0;
const unsigned long GRAVITY_CAPTURE_TIMEOUT_MS = 8000UL;
const unsigned long GRAVITY_CAPTURE_SETTLE_MS = 250UL;
const int GRAVITY_CAPTURE_SAMPLES = 5;
float gravityCaptureSums[3] = {0.0f, 0.0f, 0.0f};
int gravityCaptureCounts[3] = {0, 0, 0};
unsigned long gravityCaptureLastReadMs[3] = {0, 0, 0};

// ================= PATIENT REFERENCE CALIBRATION =================
float patientReferenceX = 0.0f;
float patientReferenceZ = 0.0f;
bool patientCalibrationValid = false;
bool patientCalibrationPending = false;
float patientCalSumX = 0.0f;
float patientCalSumZ = 0.0f;
int patientCalSampleCount = 0;
unsigned long patientCalLastReadMs[3] = {0, 0, 0};
const int PATIENT_CAL_REQUIRED_SAMPLES = 20;

// Tolerances for "robot is at HOME" (motor steps).
const long HOME_TOLERANCE_M1 = 2;
const long HOME_TOLERANCE_M2 = 5;
const long HOME_TOLERANCE_M3 = 5;

// ================= POSITIONING (MOVE_HOME / MOVE_XYZ) =================
bool positionMoveActive = false;
unsigned long positionMoveStartedMs = 0;
const unsigned long POSITION_MOVE_TIMEOUT_MS = 120000UL;

// ================= GRAVITY COMPENSATION CALIBRATION =================

// M2: 2000 steps = 90 degrees
const float M2_STEPS_PER_90_DEG = 2000.0f;

float homeDeadX = 0.0f;
float homeDeadZ = 0.0f;

bool calibrationValid = false;
bool calibrationActive = false;

float expectedDeadX = 0.0f;
float expectedDeadZ = 0.0f;
float currentThetaDeg = 0.0f;


// ================= UART =================

#define RXD2 4
#define TXD2 5

HardwareSerial MegaSerialPort(1);

// ============================================================
// UART COMMUNICATION LOGGER - ESP32 <-> MEGA
// ============================================================
class LoggedMegaSerial
{
public:
  explicit LoggedMegaSerial(HardwareSerial &serial) : port(serial) {}

  void begin(unsigned long baud, uint32_t config, int8_t rxPin, int8_t txPin)
  {
    port.begin(baud, config, rxPin, txPin);
  }

  int available() { return port.available(); }
  int read()      { return port.read(); }
  void flush()    { port.flush(); }

  size_t print(const String &v)   { size_t n = port.print(v);    txLine += v;            return n; }
  size_t print(const char *v)     { size_t n = port.print(v);    if (v) txLine += v;     return n; }
  size_t print(char v)            { size_t n = port.print(v);    txLine += v;            return n; }
  size_t print(int v)             { size_t n = port.print(v);    txLine += String(v);    return n; }
  size_t print(unsigned int v)    { size_t n = port.print(v);    txLine += String(v);    return n; }
  size_t print(long v)            { size_t n = port.print(v);    txLine += String(v);    return n; }
  size_t print(unsigned long v)   { size_t n = port.print(v);    txLine += String(v);    return n; }
  size_t print(float v, int digits)  { size_t n = port.print(v, digits); txLine += String(v, digits); return n; }
  size_t print(double v, int digits) { size_t n = port.print(v, digits); txLine += String(v, digits); return n; }

  size_t println()                { size_t n = port.println();   logTxLine(); return n; }
  size_t println(const String &v) { size_t n = port.println(v);  txLine += v;            logTxLine(); return n; }
  size_t println(const char *v)   { size_t n = port.println(v);  if (v) txLine += v;     logTxLine(); return n; }
  size_t println(char v)          { size_t n = port.println(v);  txLine += v;            logTxLine(); return n; }
  size_t println(int v)           { size_t n = port.println(v);  txLine += String(v);    logTxLine(); return n; }
  size_t println(unsigned int v)  { size_t n = port.println(v);  txLine += String(v);    logTxLine(); return n; }
  size_t println(long v)          { size_t n = port.println(v);  txLine += String(v);    logTxLine(); return n; }
  size_t println(unsigned long v) { size_t n = port.println(v);  txLine += String(v);    logTxLine(); return n; }
  size_t println(float v, int digits)  { size_t n = port.println(v, digits); txLine += String(v, digits); logTxLine(); return n; }
  size_t println(double v, int digits) { size_t n = port.println(v, digits); txLine += String(v, digits); logTxLine(); return n; }

private:
  HardwareSerial &port;
  String txLine;

  void logTxLine()
  {
    txLine.trim();
    if (txLine.length() > 0)
    {
      // DATA lines are sent 20x per second; logging them floods USB.
      if (!txLine.startsWith("DATA,"))
      {
        Serial.print("UART_TX_MEGA: ");
        Serial.println(txLine);
      }
    }
    txLine = "";
  }
};

LoggedMegaSerial MegaSerial(MegaSerialPort);


// ================= BLE =================

#define BLE_DEVICE_NAME   "BloomRehab-ESP32"
#define SERVICE_UUID      "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
#define CHAR_UUID_RX      "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"   // phone writes here
#define CHAR_UUID_TX      "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"   // ESP notifies here

BLEServer *bleServer = nullptr;
BLECharacteristic *bleTxChar = nullptr;
bool bleDeviceConnected = false;


// ================= RECORD STRUCTURE =================

struct RecordData
{
  float weight1;
  float weight2;
  float weight3;

  long position1;
  long position2;
  long position3;
};


// ============================================================
// LIVE RECORDING BUFFER (PSRAM)
// ============================================================

const int MAX_SAMPLES_CAP = 10000;
int actualMaxSamples = 0;
bool usingPsram = false;

RecordData *recordBuffer = nullptr;
int recordCount = 0;


// ================= UPLOADED PLAYBACK BUFFER (PSRAM) =================

RecordData *playBuffer = nullptr;
int playBufferCount = 0;

bool uploadInProgress = false;
int uploadExpectedCount = 0;
int uploadReceivedCount = 0;


// ================= ACTIVE PLAYBACK SOURCE =================

RecordData *activeBuffer = nullptr;
int activeCount = 0;


// ================= MODES =================

bool recording = false;
bool playing = false;
bool freeMode = false;
bool motionFreeModeActive = false;
int motionFreeExpectedPoints = 0;
int motionFreeReceivedPoints = 0;
bool freeModeReady = false;

// Free Mode DATA timer (global so it can be reset on every start).
unsigned long lastFreeTime = 0;

bool strengthTestActive = false;
bool elasticModeActive = false;
bool trajectoryModeActive = false;

// ================= TRAJECTORY SESSION (BLE CONFIG) =================
bool trajectoryConfigReceived = false;
bool trajectoryConfigWaitingMegaAck = false;
unsigned long trajectoryConfigSentMs = 0;
const unsigned long TRAJ_CONFIG_ACK_TIMEOUT_MS = 2000UL;
bool trajectoryResting = false;
bool trajectoryRestartPending = false;

String trajectoryControlMode = "PASSIVE";
float trajectoryControlThreshold = 1.0f;

int trajectoryTotalSets = 1;
int trajectoryRepsPerSet = 1;
int trajectoryRestSeconds = 0;
int trajectoryCurrentSet = 1;
int trajectoryCurrentRep = 1;
unsigned long trajectoryRestStartTime = 0;

// ================= ANKLE MOMENT SESSION =================
bool ankleMomentActive = false;
bool ankleMomentResting = false;
float ankleAngleDegrees = 0.0f;
int ankleTotalSets = 1;
int ankleRepsPerSet = 1;
int ankleRestSeconds = 0;
int ankleCurrentSet = 1;
int ankleCurrentRep = 1;
unsigned long ankleRestStartTime = 0;

unsigned long lastStrengthSendTime = 0;

bool waitingForHomeConfirmation = false;

// ---- multi-step SERIAL UI state (USB debugging only) ----
bool waitingForPlayMode     = false;
bool waitingForThreshold    = false;
bool waitingForSetsRepsRest = false;

String pendingMegaModeStr = "";
float  pendingDefaultThreshold = 0;

float assistThresholds[6] = {1,1,1,1,1,1};
float resistThresholds[6] = {2.5,2.5,2.5,2.5,2.5,2.5};
float triggeredThresholds[6] = {1.5,1.5,1.5,1.5,1.5,1.5};
float recordThresholds[6] = {1.5,1.5,1.5,1.5,1.5,1.5};
float globalSpeedFactor = 1.0f;
const float GLOBAL_SPEED_MIN = 0.5f;
const float GLOBAL_SPEED_MAX = 2.0f;


// ================= ACTIVE PLAYBACK SESSION =================

String activeMegaModeStr = "";
float  activeThreshold   = -1;

int totalSets  = 1;
int repsPerSet = 1;
int restSeconds = 0;

int currentSet = 0;
int currentRep = 0;

bool resting = false;
unsigned long restStartTime = 0;


// ================= GETDATA ACK/FLOW-CONTROL STATE =================

bool sendingData = false;
int  sendIndex = 0;
int  sendSeq = 0;
int  lastSentBatchCount = 0;
String lastSentPacket = "";
unsigned long lastSendTime = 0;
int  sendRetries = 0;

const int SEND_BATCH = 4;
const unsigned long ACK_TIMEOUT_MS = 3000;
const int MAX_SEND_RETRIES = 5;


// ================= TIMING =================

// Single source of truth for sample rate: 50 ms -> 20 samples/sec.
const unsigned long SAMPLE_INTERVAL_MS = 50;

unsigned long lastRecordTime = 0;
const unsigned long RECORD_INTERVAL = SAMPLE_INTERVAL_MS;

long motorPosition1 = 0, motorPosition2 = 0, motorPosition3 = 0;

int playIndex = 0;
unsigned long lastPlayTime = 0;

bool playbackStartupHold = false;
bool playbackFirstTargetSent = false;

const unsigned long PLAY_STARTUP_TIMEOUT_MS = 20000UL;
const int MAX_PLAY_STARTUP_RETRIES = 3;
unsigned long playbackStartupTargetTime = 0;
int playbackStartupRetries = 0;

const unsigned long PLAY_INTERVAL = 2 * SAMPLE_INTERVAL_MS;

String megaLine = "";


// ============================================================
// BLE CALLBACKS
// ============================================================
void handleBleCommand(String cmd);
class ServerCallbacks : public BLEServerCallbacks
{
  void onConnect(BLEServer *server) override
  {
    bleDeviceConnected = true;
    Serial.println("BLE: phone connected");
  }

  void onDisconnect(BLEServer *server) override
  {
    bleDeviceConnected = false;
    Serial.println("BLE: phone disconnected, restarting advertising");

    sendingData = false;
    strengthTestActive = false;

    delay(200);
    server->getAdvertising()->start();
  }
};

// ============================================================
// BLE COMMAND QUEUE
// onWrite() runs in the BLE stack's own FreeRTOS task, NOT in loop().
// Previously it called handleBleCommand() directly, so a command such
// as TRAJ_CONFIG was written to the Mega UART at the same moment loop()
// was writing a DATA line. The bytes interleaved, e.g.
//   "DATA,-0.0TRAJ_CONFIG,ASSISTIVE,...\n21,0.005\n"
// The Mega could not parse it, never replied TRAJ_CONFIG_OK, and the
// ESP stayed stuck in "waitingForMegaAck". PASSIVE worked only because
// no DATA is streamed in passive mode.
// Now onWrite() only copies the text into a queue; loop() executes it.
// ============================================================
#define BLE_CMD_MAX_LEN     512
#define BLE_CMD_QUEUE_DEPTH 32

struct BleCmd { char text[BLE_CMD_MAX_LEN]; };

QueueHandle_t bleCmdQueue = nullptr;
volatile bool bleCmdOverflow = false;

class RxCallbacks : public BLECharacteristicCallbacks
{
  void onWrite(BLECharacteristic *characteristic) override
  {
    static BleCmd cmd;   // only the BLE task uses this buffer

    // Copy the value FIRST. getValue() returns a temporary; taking
    // .c_str() of it directly gives a pointer to freed memory, which
    // made every phone command arrive empty (HOME, PING, ... ignored).
    String value = String(characteristic->getValue().c_str());
    const char *src = value.c_str();
    size_t len = value.length();
    if (len == 0) return;
    if (len >= BLE_CMD_MAX_LEN) len = BLE_CMD_MAX_LEN - 1;

    memcpy(cmd.text, src, len);
    cmd.text[len] = '\0';

    if (bleCmdQueue == nullptr ||
        xQueueSend(bleCmdQueue, &cmd, 0) != pdTRUE)
    {
      bleCmdOverflow = true;
    }
  }
};

// Called from loop(): executes queued phone commands in loop context,
// so all Mega UART writes come from one task and never interleave.
void processBleCommandQueue()
{
  if (bleCmdQueue == nullptr) return;

  static BleCmd cmd;
  while (xQueueReceive(bleCmdQueue, &cmd, 0) == pdTRUE)
  {
    String value = String(cmd.text);
    value.trim();
    if (value.length() > 0)
      handleBleCommand(value);
  }

  if (bleCmdOverflow)
  {
    bleCmdOverflow = false;
    bleNotify("ERR:BLE_QUEUE_FULL");
  }
}

void bleNotify(String s)
{
  // SD / FREE_POS stream at 20 Hz; don't mirror them to USB.
  if (!s.startsWith("SD,") && !s.startsWith("FREE_POS,"))
    Serial.println(s);

  if (bleDeviceConnected && bleTxChar != nullptr)
  {
    bleTxChar->setValue(s.c_str());
    bleTxChar->notify();
  }
}

void setupBle()
{
  bleCmdQueue = xQueueCreate(BLE_CMD_QUEUE_DEPTH, sizeof(BleCmd));
  if (bleCmdQueue == nullptr)
    Serial.println("ERROR: could not create BLE command queue");

  BLEDevice::init(BLE_DEVICE_NAME);

  bleServer = BLEDevice::createServer();
  bleServer->setCallbacks(new ServerCallbacks());

  BLEService *service = bleServer->createService(SERVICE_UUID);

  bleTxChar = service->createCharacteristic(
      CHAR_UUID_TX,
      BLECharacteristic::PROPERTY_NOTIFY);
  bleTxChar->addDescriptor(new BLE2902());

  BLECharacteristic *rxChar = service->createCharacteristic(
      CHAR_UUID_RX,
      BLECharacteristic::PROPERTY_WRITE);
  rxChar->setCallbacks(new RxCallbacks());

  service->start();

  BLEAdvertising *advertising = bleServer->getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->setScanResponse(true);
  advertising->start();

  Serial.println("BLE advertising started as \"" BLE_DEVICE_NAME "\"");
}


// ============================================================
// SETUP
// ============================================================

void setup()
{
  Serial.begin(115200);
  delay(1000);

  MegaSerial.begin(115200, SERIAL_8N1, RXD2, TXD2);

  Serial.println();
  Serial.println("====================================");
  Serial.println(" ESP32-S3  HX711 + MEGA UART + BLE");
  Serial.println("====================================");

  setupRecordBuffer();

  setupBle();

  scale1.begin(dataPin1, clockPin1);
  scale2.begin(dataPin2, clockPin2);
  scale3.begin(dataPin3, clockPin3);

  scale1.set_scale(calibration_factor1);
  scale2.set_scale(calibration_factor2);
  scale3.set_scale(calibration_factor3);

  Serial.println("Checking HX711...");
  Serial.print("LC1: "); Serial.println(scale1.is_ready() ? "READY" : "NOT READY");
  Serial.print("LC2: "); Serial.println(scale2.is_ready() ? "READY" : "NOT READY");
  Serial.print("LC3: "); Serial.println(scale3.is_ready() ? "READY" : "NOT READY");

  Serial.println();
  Serial.println("HX711 TARE: mechanically unload the load cells.");
  Serial.println("Taring in 3 seconds...");
  delay(3000);
  scale1.tare();
  scale2.tare();
  scale3.tare();
  Serial.println("Tare complete.");


  Serial.println();
  Serial.println("Serial commands (USB debug):");
  Serial.println("LUT_START / PATIENT_CALIBRATE / record / stop / play / clear");
  Serial.println("====================================");
}


// ============================================================
// PSRAM BUFFER SETUP
// ============================================================

void setupRecordBuffer()
{
  size_t recordSize = sizeof(RecordData);

  Serial.println();
  Serial.println("---------------- MEMORY CHECK ----------------");
  Serial.print("PSRAM detected: "); Serial.println(psramFound() ? "YES" : "NO");
  Serial.print("Free PSRAM: "); Serial.print(ESP.getFreePsram() / 1024); Serial.println(" KB");
  Serial.print("Free internal heap: "); Serial.print(ESP.getFreeHeap() / 1024); Serial.println(" KB");
  Serial.println("------------------------------------------------");

  if (psramFound() && ESP.getFreePsram() > recordSize * 100)
  {
    size_t usablePsram = (size_t)(ESP.getFreePsram() * 0.5);
    actualMaxSamples = usablePsram / recordSize;
    if (actualMaxSamples > MAX_SAMPLES_CAP) actualMaxSamples = MAX_SAMPLES_CAP;

    recordBuffer = (RecordData *)ps_malloc(actualMaxSamples * recordSize);
    if (recordBuffer != nullptr) usingPsram = true;
  }

  if (recordBuffer == nullptr)
  {
    Serial.println("PSRAM not usable - falling back to internal RAM (LIMITED CAPACITY).");

    long usableHeap = ESP.getFreeHeap() - 40000;
    if (usableHeap < 0) usableHeap = 0;

    actualMaxSamples = usableHeap / recordSize;
    if (actualMaxSamples > MAX_SAMPLES_CAP) actualMaxSamples = MAX_SAMPLES_CAP;

    if (actualMaxSamples > 0)
      recordBuffer = (RecordData *)malloc(actualMaxSamples * recordSize);

    usingPsram = false;
  }

  if (recordBuffer == nullptr || actualMaxSamples <= 0)
  {
    Serial.println("MEMORY ALLOCATION FAILED!");
    while (1) delay(1000);
  }

  Serial.print("Recording buffer: ");
  Serial.print(actualMaxSamples);
  Serial.print(" samples (");
  Serial.print(usingPsram ? "PSRAM" : "INTERNAL RAM - enable PSRAM!");
  Serial.println(")");
}

// ============================================================
// REAL-TIME GRAVITY COMPENSATION
// ============================================================

void calculateExpectedDeadWeight(float &expectedX, float &expectedZ)
{
    if (!calibrationValid)
    {
        expectedX = 0.0f;
        expectedZ = 0.0f;
        expectedDeadX = 0.0f;
        expectedDeadZ = 0.0f;
        currentThetaDeg = 0.0f;
        return;
    }

    currentThetaDeg = ((float)motorPosition2 / M2_STEPS_PER_90_DEG) * 90.0f;

    float thetaRad = currentThetaDeg * PI / 180.0f;

    float s = sinf(thetaRad);
    float c = cosf(thetaRad);

    expectedX = (homeDeadX * c) + (homeDeadZ * s);
    expectedZ = (-homeDeadX * s) + (homeDeadZ * c);

    expectedDeadX = expectedX;
    expectedDeadZ = expectedZ;
}


// ============================================================
// GRAVITY LUT HELPERS
// ============================================================

// LUT row for an M2 step position (row 0 = +2000, row 160 = -2000).
int gravityLUTIndexFor(long m2Position)
{
    long rounded = lroundf((float)m2Position / GRAVITY_LUT_STEP) * GRAVITY_LUT_STEP;
    rounded = constrain(rounded, -GRAVITY_LUT_LIMIT, GRAVITY_LUT_LIMIT);
    return (int)((GRAVITY_LUT_LIMIT - rounded) / GRAVITY_LUT_STEP);
}

bool robotAtHome()
{
    return labs(motorPosition1) <= HOME_TOLERANCE_M1 &&
           labs(motorPosition2) <= HOME_TOLERANCE_M2 &&
           labs(motorPosition3) <= HOME_TOLERANCE_M3;
}

// Any therapy mode or data transfer that owns the motors / UART.
bool therapyModeActive()
{
    return recording || playing || freeMode || motionFreeModeActive ||
           strengthTestActive || elasticModeActive || trajectoryModeActive ||
           ankleMomentActive || uploadInProgress || sendingData;
}

// Any calibration or positioning step in progress.
bool calibrationBusy()
{
    return gravityLUTRecording || gravityLUTLoading || pendingTare != TARE_NONE ||
           patientCalibrationPending || calibrationActive || positionMoveActive;
}

// Clears the LUT and every calibration that depends on it.
void resetGravityCalibration()
{
    gravityLUTValid = false;
    calibrationValid = false;
    patientCalibrationValid = false;
    patientCalibrationPending = false;
    patientCalSampleCount = 0;
    patientCalSumX = 0.0f;
    patientCalSumZ = 0.0f;
    gravityLUTRecording = false;
    gravityLUTLoading = false;
    gravityCapturePending = false;
    gravityLUTCapturedCount = 0;
    gravityLUTCompletionPending = false;

    for (int i = 0; i < GRAVITY_LUT_SIZE; i++)
    {
        gravityLUTCaptured[i] = false;
        gravityLUT[i][0] = 0.0f;
        gravityLUT[i][1] = 0.0f;
        gravityLUT[i][2] = 0.0f;
    }
}

// Parses up to maxValues comma-separated floats. Returns the count, or
// -1 if any value is not a finite number.
int parseFloatList(const String &text, float out[], int maxValues)
{
    int count = 0;
    int start = 0;
    const int len = text.length();

    while (start <= len && count < maxValues)
    {
        int comma = text.indexOf(',', start);
        if (comma < 0) comma = len;

        String token = text.substring(start, comma);
        token.trim();
        if (token.length() == 0) return -1;

        char *end = nullptr;
        float value = strtof(token.c_str(), &end);
        if (end == token.c_str() || *end != '\0' || !isfinite(value)) return -1;

        out[count++] = value;
        start = comma + 1;
        if (comma == len) break;
    }
    // Reject trailing values beyond maxValues.
    if (start < len) return -1;
    return count;
}

// LUT_GET,<start>,<count>  ->  LUT_ROWS,<start>,<count>,v,v,v,...
void sendGravityLUTRows(const String &args)
{
    float header[2];
    if (parseFloatList(args, header, 2) != 2)
    {
        bleNotify("ERR:LUT_GET_FORMAT");
        return;
    }
    int start = (int)header[0];
    int count = (int)header[1];

    if (!gravityLUTValid)
    {
        bleNotify("ERR:LUT_NOT_VALID");
        return;
    }
    if (start < 0 || count < 1 || count > LUT_TRANSFER_MAX_ROWS ||
        start + count > GRAVITY_LUT_SIZE)
    {
        bleNotify("ERR:LUT_GET_RANGE");
        return;
    }

    String line = "LUT_ROWS," + String(start) + "," + String(count);
    for (int r = start; r < start + count; r++)
    {
        for (int c = 0; c < 3; c++)
        {
            line += ",";
            line += String(gravityLUT[r][c], 4);
        }
    }
    bleNotify(line);
}

// LUT_ROWS,<start>,<count>,v,v,v,...  (phone -> ESP while loading)
void receiveGravityLUTRows(const String &args)
{
    if (!gravityLUTLoading)
    {
        bleNotify("ERR:LUT_NOT_LOADING");
        return;
    }

    float values[2 + LUT_TRANSFER_MAX_ROWS * 3];
    int n = parseFloatList(args, values, 2 + LUT_TRANSFER_MAX_ROWS * 3);
    if (n < 5)
    {
        bleNotify("ERR:LUT_ROWS_FORMAT");
        return;
    }

    int start = (int)values[0];
    int count = (int)values[1];
    if (start < 0 || count < 1 || count > LUT_TRANSFER_MAX_ROWS ||
        start + count > GRAVITY_LUT_SIZE || n != 2 + count * 3)
    {
        bleNotify("ERR:LUT_ROWS_FORMAT");
        return;
    }

    for (int i = 2; i < n; i++)
    {
        if (fabsf(values[i]) > LUT_VALUE_ABS_MAX)
        {
            bleNotify("ERR:LUT_VALUE_RANGE");
            return;
        }
    }

    for (int r = 0; r < count; r++)
    {
        int row = start + r;
        for (int c = 0; c < 3; c++)
            gravityLUT[row][c] = values[2 + r * 3 + c];
        if (!gravityLUTCaptured[row])
        {
            gravityLUTCaptured[row] = true;
            gravityLUTCapturedCount++;
        }
    }

    bleNotify("LUT_ROWS_OK," + String(start) + "," + String(count));
}

void finishGravityLUTLoad()
{
    if (!gravityLUTLoading)
    {
        bleNotify("ERR:LUT_NOT_LOADING");
        return;
    }

    gravityLUTLoading = false;

    if (gravityLUTCapturedCount != GRAVITY_LUT_SIZE)
    {
        resetGravityCalibration();
        bleNotify("ERR:LUT_INCOMPLETE");
        return;
    }

    gravityLUTValid = true;
    calibrationValid = true;
    Serial.println("Saved gravity LUT loaded from phone (161 rows).");
    bleNotify("LUT_LOADED");
}

void handlePositionMoveTimeout()
{
    if (!positionMoveActive) return;
    if (millis() - positionMoveStartedMs < POSITION_MOVE_TIMEOUT_MS) return;

    positionMoveActive = false;
    MegaSerial.println("MOVE_STOP");
    bleNotify("ERR:MOVE_TIMEOUT");
}


// ============================================================
// COMPENSATED LIVE LOAD-CELL READINGS
// ============================================================

void getCompensatedWeights(float &c1, float &c2, float &c3)
{
    if (!gravityLUTValid)
    {
        c1 = weight1;
        c2 = weight2;
        c3 = weight3;
        return;
    }

    currentThetaDeg =
        ((float)motorPosition2 / M2_STEPS_PER_90_DEG) * 90.0f;

    float thetaRad = currentThetaDeg * PI / 180.0f;

    float s = sinf(thetaRad);
    float c = cosf(thetaRad);

    int index = gravityLUTIndexFor(motorPosition2);

    float linkageX = gravityLUT[index][0];
    float linkageZ = gravityLUT[index][1];

    float expectedPatientX = 0.0f;
    float expectedPatientZ = 0.0f;

    if (patientCalibrationValid)
    {
        expectedPatientX =
            ((patientReferenceX * c) -
            (patientReferenceZ * s));

        expectedPatientZ =
            (-patientReferenceX * s) +
            (patientReferenceZ * c);
    }

#if COMP_DEBUG
    static unsigned long lastCompDebug = 0;

    if (millis() - lastCompDebug >= 250)
    {
        lastCompDebug = millis();

        Serial.println("\n===== PATIENT COMPENSATION DEBUG =====");
        Serial.print("M2 STEPS: ");
        Serial.println(motorPosition2);
        Serial.print("ANGLE: ");
        Serial.println(currentThetaDeg, 2);
        Serial.print("RAW LC1,LC2: ");
        Serial.print(weight1, 3);
        Serial.print(", ");
        Serial.println(weight2, 3);
        Serial.print("LUT LC1,LC2: ");
        Serial.print(linkageX, 3);
        Serial.print(", ");
        Serial.println(linkageZ, 3);
        Serial.print("PATIENT EXPECTED X,Z: ");
        Serial.print(expectedPatientX, 3);
        Serial.print(", ");
        Serial.println(expectedPatientZ, 3);
        Serial.print("FINAL COMPENSATED X,Z: ");
        Serial.print(weight1 - linkageX - expectedPatientX, 3);
        Serial.print(", ");
        Serial.println(weight2 - linkageZ - expectedPatientZ, 3);
        Serial.println("======================================");
    }
#endif

    c1 = weight1 - linkageX - expectedPatientX;
    c2 = weight2 - linkageZ - expectedPatientZ;

    c3 = weight3 - gravityLUT[index][2];

    expectedDeadX = linkageX;
    expectedDeadZ = linkageZ;
}


void executePatientCalibration()
{
    if (!patientCalibrationPending) return;

    if (!gravityLUTValid)
    {
        patientCalibrationPending = false;
        bleNotify("ERR:LINKAGE_LUT_REQUIRED");
        return;
    }

    if (labs(motorPosition2) > HOME_TOLERANCE_M2 || positionMoveActive)
    {
        patientCalibrationPending = false;
        bleNotify("ERR:Z_NOT_LEVEL");
        return;
    }

    if (!hx711Alive())
    {
        patientCalibrationPending = false;
        bleNotify("ERR:HX711_NOT_READY");
        return;
    }

    bool allFresh = true;
    for (int i = 0; i < 3; i++)
    {
        if (lastReadMs[i] == 0 || lastReadMs[i] == patientCalLastReadMs[i])
            allFresh = false;
    }
    if (!allFresh) return;

    for (int i = 0; i < 3; i++) patientCalLastReadMs[i] = lastReadMs[i];

    // Patient reference is taken with M2 level (theta = 0), so the
    // linkage share is the LUT row for the current M2 position.
    const int lutIndex = gravityLUTIndexFor(motorPosition2);
    float patientX = weight1 - gravityLUT[lutIndex][0];
    float patientZ = weight2 - gravityLUT[lutIndex][1];

    patientCalSumX += patientX;
    patientCalSumZ += patientZ;
    patientCalSampleCount++;

    if (patientCalSampleCount < PATIENT_CAL_REQUIRED_SAMPLES)
    {
        bleNotify("PATIENT_CAL_PROGRESS," + String(patientCalSampleCount) + "," +
                  String(PATIENT_CAL_REQUIRED_SAMPLES));
        return;
    }

    patientReferenceX = patientCalSumX / PATIENT_CAL_REQUIRED_SAMPLES;
    patientReferenceZ = patientCalSumZ / PATIENT_CAL_REQUIRED_SAMPLES;

    if (!isfinite(patientReferenceX) || !isfinite(patientReferenceZ))
    {
        patientCalibrationValid = false;
        patientCalibrationPending = false;
        bleNotify("ERR:PATIENT_CALIBRATION_FAILED");
        return;
    }

    patientCalibrationValid = true;
    patientCalibrationPending = false;

    Serial.println("========== PATIENT REFERENCE ==========");
    Serial.print("Patient reference X: "); Serial.println(patientReferenceX, 3);
    Serial.print("Patient reference Z: "); Serial.println(patientReferenceZ, 3);
    Serial.println("Patient angle compensation enabled.");
    Serial.println("=======================================");

    bleNotify("PATIENT_CALIBRATION_DONE");
}

void beginGravityLUTCapture(long position)
{
    if (!gravityLUTRecording || gravityCapturePending)
    {
        MegaSerial.println("CAL_FAIL," + String(position));
        return;
    }

    if (position < -GRAVITY_LUT_LIMIT ||
        position > GRAVITY_LUT_LIMIT ||
        (position % GRAVITY_LUT_STEP) != 0)
    {
        MegaSerial.println("CAL_FAIL," + String(position));
        return;
    }

    int index = (GRAVITY_LUT_LIMIT - position) / GRAVITY_LUT_STEP;
    if (index < 0 || index >= GRAVITY_LUT_SIZE || gravityLUTCaptured[index])
    {
        MegaSerial.println("CAL_FAIL," + String(position));
        return;
    }

    gravityCapturePosition = position;
    gravityCaptureStartedMs = millis();
    gravityCapturePending = true;

    for (int i = 0; i < 3; i++)
    {
        gravityCaptureSums[i] = 0.0f;
        gravityCaptureCounts[i] = 0;
        gravityCaptureLastReadMs[i] = lastReadMs[i];
    }

    Serial.print("CAL_POINT received; waiting for fresh HX711 samples at ");
    Serial.println(position);
}

void processPendingGravityCapture()
{
    if (!gravityCapturePending) return;

    if (millis() - gravityCaptureStartedMs > GRAVITY_CAPTURE_TIMEOUT_MS)
    {
        long failedPosition = gravityCapturePosition;
        gravityCapturePending = false;
        gravityLUTRecording = false;
        gravityLUTValid = false;
        calibrationValid = false;

        MegaSerial.println("CAL_FAIL," + String(failedPosition));
        bleNotify("ERR:CAL_CAPTURE_TIMEOUT");
        return;
    }

    float values[3] = {weight1, weight2, weight3};

    for (int i = 0; i < 3; i++)
    {
        if (gravityCaptureCounts[i] >= GRAVITY_CAPTURE_SAMPLES) continue;

        if (lastReadMs[i] != 0 &&
            lastReadMs[i] != gravityCaptureLastReadMs[i])
        {
            gravityCaptureLastReadMs[i] = lastReadMs[i];
            gravityCaptureSums[i] += values[i];
            gravityCaptureCounts[i]++;
        }
    }

    if (gravityCaptureCounts[0] < GRAVITY_CAPTURE_SAMPLES ||
        gravityCaptureCounts[1] < GRAVITY_CAPTURE_SAMPLES ||
        gravityCaptureCounts[2] < GRAVITY_CAPTURE_SAMPLES)
        return;

    int index = (GRAVITY_LUT_LIMIT - gravityCapturePosition) / GRAVITY_LUT_STEP;
    if (index < 0 || index >= GRAVITY_LUT_SIZE)
    {
        gravityCapturePending = false;
        gravityLUTRecording = false;
        MegaSerial.println("CAL_FAIL," + String(gravityCapturePosition));
        bleNotify("ERR:LUT_BAD_INDEX");
        return;
    }

    for (int i = 0; i < 3; i++)
        gravityLUT[index][i] = gravityCaptureSums[i] / GRAVITY_CAPTURE_SAMPLES;

    gravityLUTCaptured[index] = true;
    gravityLUTCapturedCount++;

    long capturedPosition = gravityCapturePosition;
    gravityCapturePending = false;

    Serial.print("LUT captured @ ");
    Serial.print(capturedPosition);
    Serial.print(" | ");
    Serial.print(gravityLUT[index][0], 3);
    Serial.print(", ");
    Serial.print(gravityLUT[index][1], 3);
    Serial.print(", ");
    Serial.println(gravityLUT[index][2], 3);

    bleNotify("LUT_PROGRESS," + String(gravityLUTCapturedCount) + "," +
              String(GRAVITY_LUT_SIZE));

    if (gravityLUTCompletionPending)
    {
      gravityLUTCompletionPending = false;
      gravityLUTRecording = false;
      if (gravityLUTCapturedCount == GRAVITY_LUT_SIZE)
      {
        gravityLUTValid = true;
        calibrationValid = true;
        bleNotify("GRAVITY_CAL_COMPLETE");
      }
      else
      {
        gravityLUTValid = false;
        calibrationValid = false;
        bleNotify("ERR:LUT_INCOMPLETE");
      }
    }
}

void executeGravityTare()
{
    if (pendingTare == TARE_NONE) return;
    const TarePurpose purpose = pendingTare;
    pendingTare = TARE_NONE;

    if (!hx711Alive())
    {
        bleNotify("ERR:HX711_NOT_READY");
        return;
    }

    Serial.println("Taring all three HX711 channels at HOME...");
    scale1.tare(10);
    scale2.tare(10);
    scale3.tare(10);

    weight1 = 0.0f;
    weight2 = 0.0f;
    weight3 = 0.0f;

    resetGravityCalibration();
    bleNotify("TARE_DONE");

    if (purpose == TARE_FOR_LOAD)
    {
        gravityLUTLoading = true;
        Serial.println("Tare complete. Waiting for saved LUT rows from phone.");
        bleNotify("LUT_LOAD_READY");
        return;
    }

    gravityLUTRecording = true;
    MegaSerial.println("CALIBRATE");
    Serial.println("Tare complete. Mega sweep requested.");
    bleNotify("GRAVITY_CAL_STARTED");
}


// ============================================================
// COMPENSATION DEBUG
// ============================================================

void printCompensationDebug(const char *mode, bool forcePrint = false)
{
    static unsigned long lastDebug = 0;

    if (!forcePrint && millis() - lastDebug < 250)
        return;

    lastDebug = millis();

    float c1, c2, c3;
    getCompensatedWeights(c1, c2, c3);

    Serial.println();
    Serial.println("========== LIVE COMPENSATION ==========");
    Serial.print("MODE: ");
    Serial.println(mode);
    Serial.print("M2 STEPS: ");
    Serial.println(motorPosition2);
    Serial.print("ANGLE: ");
    Serial.print(currentThetaDeg, 2);
    Serial.println(" deg");
    Serial.print("CALIBRATION: ");
    Serial.println(calibrationValid ? "VALID" : "NOT CALIBRATED");
    Serial.println("---------------------------------------");
    Serial.print("RAW LC1: ");
    Serial.println(weight1, 3);
    Serial.print("RAW LC2: ");
    Serial.println(weight2, 3);
    Serial.print("RAW LC3: ");
    Serial.println(weight3, 3);
    Serial.println("---------------------------------------");
    Serial.print("EXPECTED DEAD X: ");
    Serial.println(expectedDeadX, 3);
    Serial.print("EXPECTED DEAD Z: ");
    Serial.println(expectedDeadZ, 3);
    Serial.print("PATIENT CALIBRATION: ");
    Serial.println(patientCalibrationValid ? "VALID" : "NOT CALIBRATED");
    Serial.print("PATIENT REF X/Z: ");
    Serial.print(patientReferenceX, 3);
    Serial.print(", ");
    Serial.println(patientReferenceZ, 3);
    Serial.println("---------------------------------------");
    Serial.print("COMPENSATED LC1: ");
    Serial.println(c1, 3);
    Serial.print("COMPENSATED LC2: ");
    Serial.println(c2, 3);
    Serial.print("COMPENSATED LC3: ");
    Serial.println(c3, 3);
    Serial.println("=======================================");
}

// ============================================================
// FREE MODE
// Sends position-compensated live force to Mega at a steady 20 Hz.
// FIX: timer is global, reset on FREE_READY, and never sends a burst
// to "catch up" (that burst flooded the Mega and caused jerks).
// ============================================================

void handleFreeMode()
{
  if (!freeMode || !freeModeReady) return;

  unsigned long now = millis();
  if (now - lastFreeTime < SAMPLE_INTERVAL_MS) return;

  // Keep a steady 50 ms cadence; if we fell behind, resync instead
  // of sending several packets back-to-back.
  if (now - lastFreeTime >= 2 * SAMPLE_INTERVAL_MS)
    lastFreeTime = now;
  else
    lastFreeTime += SAMPLE_INTERVAL_MS;

  float c1, c2, c3;
  getCompensatedWeights(c1, c2, c3);

  MegaSerial.print("DATA,");
  MegaSerial.print(c1, 3);
  MegaSerial.print(",");
  MegaSerial.print(c2, 3);
  MegaSerial.print(",");
  MegaSerial.println(c3, 3);

  bleNotify("SD," + String(c1, 3) + "," +
            String(c2, 3) + "," + String(c3, 3));
}


// ============================================================
// STRENGTH TEST (ISOMETRIC) / ELASTIC LIVE STREAM
// ============================================================

void handleStrengthTest()
{
  if (!strengthTestActive && !elasticModeActive) return;

  if (millis() - lastStrengthSendTime >= SAMPLE_INTERVAL_MS)
  {
    lastStrengthSendTime += SAMPLE_INTERVAL_MS;

    float c1, c2, c3;
    getCompensatedWeights(c1, c2, c3);

    printCompensationDebug(strengthTestActive ? "ISOMETRIC" : "ELASTIC", false);

    String packet = "SD," + String(c1, 3) + "," + String(c2, 3) + "," + String(c3, 3);
    bleNotify(packet);

    if (elasticModeActive)
    {
      MegaSerial.print("DATA,");
      MegaSerial.print(c1, 3);
      MegaSerial.print(",");
      MegaSerial.print(c2, 3);
      MegaSerial.print(",");
      MegaSerial.println(c3, 3);
    }
  }
}


// ============================================================
// PLAY IN MOTION FORCE DATA
// ============================================================
unsigned long lastMotionFreeForceSendTime = 0;

void handleMotionFreeForceData()
{
  if (!motionFreeModeActive) return;

  if (millis() - lastMotionFreeForceSendTime < SAMPLE_INTERVAL_MS)
    return;

  lastMotionFreeForceSendTime = millis();

  float c1, c2, c3;
  getCompensatedWeights(c1, c2, c3);

  MegaSerial.print("DATA,");
  MegaSerial.print(c1, 3);
  MegaSerial.print(",");
  MegaSerial.print(c2, 3);
  MegaSerial.print(",");
  MegaSerial.println(c3, 3);

  static unsigned long lastDebug = 0;
  if (millis() - lastDebug >= 250)
  {
    lastDebug = millis();
    Serial.print("MFREE_FORCE -> Mega: ");
    Serial.print(c1, 3);
    Serial.print(",");
    Serial.print(c2, 3);
    Serial.print(",");
    Serial.println(c3, 3);
  }
}


// ============================================================
// TRAJECTORY FORCE DATA
// ============================================================
unsigned long lastTrajectoryForceSendTime = 0;

void handleTrajectoryForceData()
{
  // Stream force only after the Mega has CONFIRMED the trajectory config.
  if (!trajectoryModeActive ||
      !trajectoryConfigReceived ||
      trajectoryResting ||
      trajectoryControlMode == "PASSIVE")
    return;

  if (millis() - lastTrajectoryForceSendTime < PLAY_INTERVAL)
    return;

  lastTrajectoryForceSendTime = millis();

  float c1, c2, c3;
  getCompensatedWeights(c1, c2, c3);

  MegaSerial.print("DATA,");
  MegaSerial.print(c1, 3);
  MegaSerial.print(",");
  MegaSerial.print(c2, 3);
  MegaSerial.print(",");
  MegaSerial.println(c3, 3);
}

// ============================================================
// TRAJ_CONFIG ACK TIMEOUT
// If the Mega does not answer TRAJ_CONFIG_OK, release the waiting
// state and tell the phone, so the config can simply be sent again.
// ============================================================
void handleTrajectoryConfigTimeout()
{
  if (!trajectoryConfigWaitingMegaAck) return;
  if (millis() - trajectoryConfigSentMs < TRAJ_CONFIG_ACK_TIMEOUT_MS) return;

  trajectoryConfigWaitingMegaAck = false;
  trajectoryConfigReceived = false;
  Serial.println("TRAJ_CONFIG: no TRAJ_CONFIG_OK from Mega - send TRAJ_CONFIG again");
  bleNotify("ERR:TRAJ_CONFIG_TIMEOUT");
}

// ============================================================
// TRAJECTORY SESSION HANDLER
// ============================================================
void handleTrajectorySession()
{
  if (!trajectoryModeActive || !trajectoryResting) return;

  if (millis() - trajectoryRestStartTime <
      (unsigned long)trajectoryRestSeconds * 1000UL)
    return;

  trajectoryResting = false;
  bleNotify("TRAJ_SET_STARTED," + String(trajectoryCurrentSet) + "," +
            String(trajectoryTotalSets));

  trajectoryRestartPending = true;
  MegaSerial.println("TRAJ_RESTART");
}


// ============================================================
// MAIN LOOP
// ============================================================

void loop()
{
  readHX711();
  processBleCommandQueue();
  receiveMega();
  handleTrajectoryConfigTimeout();
  processPendingGravityCapture();
  executePatientCalibration();
  executeGravityTare();
  handlePositionMoveTimeout();
  checkUserCommand();
  handleRecord();
  handleFreeMode();
  handleMotionFreeForceData();
  handleStrengthTest();
  handlePlayback();
  handleRest();
  handleAnkleMoment();
  handleTrajectoryForceData();
  handleTrajectorySession();
  handlePlaybackStartupTimeout();
  handleDataSendTimeout();
}


// ============================================================
// READ HX711
// ============================================================

void readHX711()
{
  if (scale1.is_ready()) { weight1 = scale1.get_units(1); lastReadMs[0] = millis(); }
  if (scale2.is_ready()) { weight2 = scale2.get_units(1); lastReadMs[1] = millis(); }
  if (scale3.is_ready()) { weight3 = scale3.get_units(1); lastReadMs[2] = millis(); }
}


// ============================================================
// RECEIVE MEGA
// ============================================================

void receiveMega()
{
  while (MegaSerial.available())
  {
    char c = MegaSerial.read();

    if (c == '\n')
    {
      megaLine.trim();

      if (megaLine.length() > 0 &&
          !megaLine.startsWith("POS,") &&
          !megaLine.startsWith("TARGET_ACK,") &&
          !megaLine.startsWith("FREE_POS,"))
      {
        Serial.print("UART_RX_MEGA: ");
        Serial.println(megaLine);
      }

      processMegaMessage(megaLine);
      megaLine = "";
    }
    else
    {
      megaLine += c;
      if (megaLine.length() > 180) megaLine = "";
    }
  }
}


// ============================================================
// PROCESS MEGA MESSAGE
// ============================================================

void processMegaMessage(String msg)
{
  msg.trim();

  if (msg == "ERR:BUSY")
  {
    gravityCapturePending = false;
    gravityLUTRecording = false;
    gravityLUTValid = false;
    calibrationValid = false;
    bleNotify("ERR:MEGA_BUSY");
    return;
  }

  if (msg.startsWith("CAL_POINT,"))
  {
    long calibrationPosition = msg.substring(String("CAL_POINT,").length()).toInt();
    beginGravityLUTCapture(calibrationPosition);
    return;
  }

  if (msg == "CALIBRATION_DONE")
  {
    if (gravityCapturePending)
    {
      gravityLUTCompletionPending = true;
      return;
    }

    gravityLUTRecording = false;

    if (gravityLUTCapturedCount == GRAVITY_LUT_SIZE)
    {
      gravityLUTValid = true;
      calibrationValid = true;
      Serial.println("All 161 gravity LUT positions captured.");
      bleNotify("GRAVITY_CAL_COMPLETE");
    }
    else
    {
      gravityLUTValid = false;
      calibrationValid = false;
      Serial.print("Gravity LUT incomplete. Captured: ");
      Serial.print(gravityLUTCapturedCount);
      Serial.print(" / ");
      Serial.println(GRAVITY_LUT_SIZE);
      bleNotify("ERR:LUT_INCOMPLETE");
    }
    return;
  }

  if (msg == "ERR:CALIBRATION" || msg == "ERR:CAL_ACK_TIMEOUT")
  {
    gravityCapturePending = false;
    gravityLUTRecording = false;
    gravityLUTValid = false;
    calibrationValid = false;
    patientCalibrationValid = false;
    bleNotify("ERR:CALIBRATION");
    return;
  }

  // ---------------- POSITIONING (MOVE_HOME / MOVE_XYZ) ----------------
  if (msg == "MOVE_STARTED")
  {
    if (positionMoveActive) bleNotify("MOVE_STARTED");
    return;
  }

  if (msg == "MOVE_DONE" || msg == "MOVE_STOPPED")
  {
    const bool wasActive = positionMoveActive;
    positionMoveActive = false;
    if (wasActive || msg == "MOVE_STOPPED") bleNotify(msg);
    return;
  }

  if (msg.startsWith("ERR:MOVE_"))
  {
    positionMoveActive = false;
    bleNotify(msg);
    return;
  }

  if (msg == "HOME_OK")
  {
    waitingForHomeConfirmation = false;

    motorPosition1 = 0;
    motorPosition2 = 0;
    motorPosition3 = 0;

    Serial.println();
    Serial.println("====================================");
    Serial.println(" HOME CONFIRMED BY MEGA");
    Serial.print(" Gravity calibration valid: ");
    Serial.println(calibrationValid ? "YES" : "NO");
    Serial.println("====================================");

    bleNotify("OK");
    return;
  }

  // ---------------- ANKLE MOMENT messages from Mega ----------------
  if (msg == "ANKLE_STARTED")
  {
    if (ankleMomentActive && ankleCurrentSet == 1 && ankleCurrentRep == 1 &&
        !ankleMomentResting)
      bleNotify("ANKLE_STARTED");
    return;
  }

  if (msg == "ANKLE_REP_DONE")
  {
    onAnkleRepetitionComplete();
    return;
  }

  if (msg == "ANKLE_STOPPED")
  {
    ankleMomentActive = false;
    ankleMomentResting = false;
    bleNotify("ANKLE_STOPPED");
    return;
  }

  // ---------------- TRAJECTORY CONFIG ACK FROM MEGA ----------------
  if (msg == "TRAJ_CONFIG_OK")
  {
    if (trajectoryModeActive && trajectoryConfigWaitingMegaAck)
    {
      trajectoryConfigWaitingMegaAck = false;
      trajectoryConfigReceived = true;

      Serial.println("MEGA CONFIRMED TRAJECTORY MODE + THRESHOLD");

      bleNotify("TRAJ_CONFIG_OK");
    }
    return;
  }

  if (msg.startsWith("ERR:TRAJ_"))
  {
    trajectoryConfigWaitingMegaAck = false;
    trajectoryConfigReceived = false;

    Serial.print("MEGA TRAJECTORY ERROR: ");
    Serial.println(msg);

    bleNotify(msg);
    return;
  }

  if (msg == "TRAJ_READY")
  {
    bleNotify(msg);

    if (trajectoryModeActive && !trajectoryResting && trajectoryRestartPending)
    {
      trajectoryRestartPending = false;
      MegaSerial.println("TRAJ_RUN");
    }
    return;
  }

  if (msg == "TRAJ_POINT_OK" || msg.startsWith("TRAJ_POINT_DONE,"))
  {
    bleNotify(msg);
    return;
  }

  if (msg == "TRAJ_STARTED")
  {
    bleNotify(msg);
    return;
  }

  if (msg == "TRAJ_DONE")
  {
    if (!trajectoryModeActive) return;

    bleNotify("TRAJ_REP_DONE," + String(trajectoryCurrentRep) + "," +
              String(trajectoryRepsPerSet) + "," +
              String(trajectoryCurrentSet) + "," +
              String(trajectoryTotalSets));

    if (trajectoryCurrentRep < trajectoryRepsPerSet)
    {
      trajectoryCurrentRep++;
      trajectoryRestartPending = true;
      MegaSerial.println("TRAJ_RESTART");
      return;
    }

    if (trajectoryCurrentSet < trajectoryTotalSets)
    {
      trajectoryCurrentSet++;
      trajectoryCurrentRep = 1;

      if (trajectoryRestSeconds > 0)
      {
        trajectoryResting = true;
        trajectoryRestStartTime = millis();
        bleNotify("TRAJ_RESTING," + String(trajectoryCurrentSet) + "," +
                  String(trajectoryTotalSets) + "," +
                  String(trajectoryRestSeconds));
      }
      else
      {
        trajectoryRestartPending = true;
        MegaSerial.println("TRAJ_RESTART");
      }
      return;
    }

    trajectoryModeActive = false;
    trajectoryConfigReceived = false;
    trajectoryConfigWaitingMegaAck = false;
    trajectoryResting = false;
    trajectoryRestartPending = false;
    bleNotify("TRAJ_ALL_COMPLETE");
    return;
  }

  if (msg == "TRAJ_STOPPED")
  {
    trajectoryModeActive = false;
    trajectoryConfigReceived = false;
    trajectoryConfigWaitingMegaAck = false;
    trajectoryResting = false;
    trajectoryRestartPending = false;
    bleNotify(msg);
    return;
  }

  if(msg=="RECORD_CONFIG_OK") { bleNotify("RECORD_CONFIG_OK"); return; }
  if(msg=="SPEED_OK") { bleNotify("SPEED_OK"); return; }
  if(msg=="ERR:SPEED_RANGE") { bleNotify("ERR:SPEED_RANGE"); return; }
  if(msg=="ERR:BAD_RECORD_CONFIG") { bleNotify("ERR:BAD_RECORD_CONFIG"); return; }

  if (msg == "READY")
  {
    Serial.println("Mega READY");
    recording = true;
    playing = false;
    recordCount = 0;
    lastRecordTime = millis();
    return;
  }

  if (msg == "STOPPED")
  {
    motionFreeModeActive = false;
    recording = false;
    playing = false;
    Serial.println("Mega STOPPED");
    return;
  }

  if (msg == "READY_PLAY")
  {
    Serial.println("Mega ready for playback");
    playing = true;
    recording = false;
    playIndex = 0;
    lastPlayTime = millis();
    playbackStartupHold = true;
    playbackFirstTargetSent = false;
    playbackStartupTargetTime = 0;
    playbackStartupRetries = 0;
    Serial.println("PLAYBACK STARTUP: waiting for first TARGET");
    return;
  }

  if (msg == "PLAY_STARTUP_DONE")
  {
    if (!playing || !playbackStartupHold) return;

    playbackStartupHold = false;
    playbackFirstTargetSent = false;
    playbackStartupTargetTime = 0;
    playbackStartupRetries = 0;
    playIndex = 1;

    lastPlayTime = millis();

    Serial.println("Mega completed playback startup position");
    return;
  }

  if (msg == "PLAY_DONE")
  {
    playing = false;
    playbackStartupHold = false;
    playbackFirstTargetSent = false;
    Serial.println();
    Serial.println("==== PLAYBACK COMPLETE ====");
    return;
  }

  if (msg == "ELASTIC_READY")
  {
    bleNotify("ELASTIC_STARTED");
    return;
  }

  if (msg == "ELASTIC_STOPPED")
  {
    elasticModeActive = false;
    bleNotify("ELASTIC_STOPPED");
    return;
  }

  // ---------------- PLAY IN MOTION ACKS FROM MEGA ----------------
  if (msg == "MFREE_READY")
  {
    bleNotify("MFREE_UPLOAD_READY");
    return;
  }

  if (msg == "MFREE_STARTED")
  {
    motionFreeModeActive = true;
    bleNotify("MFREE_STARTED");
    Serial.println("MFREE STARTED");
    return;
  }

  if (msg == "MFREE_STOPPED")
  {
    motionFreeModeActive = false;
    motionFreeExpectedPoints = 0;
    motionFreeReceivedPoints = 0;
    bleNotify("MFREE_STOPPED");
    Serial.println("MFREE STOPPED");
    return;
  }

  if (msg.startsWith("ERR:MFREE"))
  {
    motionFreeModeActive = false;
    bleNotify(msg);
    Serial.print("MFREE ERROR FROM MEGA: ");
    Serial.println(msg);
    return;
  }

  if (msg == "FREE_READY")
  {
    if (!freeMode) return;
    freeModeReady = true;
    lastFreeTime = millis();      // FIX: start the 20 Hz stream fresh, no burst
    bleNotify("FREE_STARTED");
    return;
  }

  if (msg.startsWith("FREE_POS,"))
  {
    if (freeMode || motionFreeModeActive) bleNotify(msg);
    return;
  }

  if (msg.startsWith("ELASTIC_STATUS,"))
  {
    bleNotify(msg);
    return;
  }

  if (msg.startsWith("POS,"))
  {
    int c1 = msg.indexOf(',');
    int c2 = msg.indexOf(',', c1 + 1);
    int c3 = msg.indexOf(',', c2 + 1);
    if (c1 < 0 || c2 < 0 || c3 < 0) return;

    motorPosition1 = msg.substring(c1 + 1, c2).toInt();
    motorPosition2 = msg.substring(c2 + 1, c3).toInt();
    motorPosition3 = msg.substring(c3 + 1).toInt();
    return;
  }
}


// ============================================================
// RECORD / STOP
// ============================================================

void startRecording()
{
  if (recording) return;

  cancelAllPrompts();

  Serial.println();
  Serial.println("Sending RECORD to Mega...");
  MegaSerial.println("RECORD");
}

void stopRecording()
{
  bool wasRecording = recording;
  bool wasPlaying   = playing;
  int  samplesJustRecorded = recordCount;
  freeMode = false;
  freeModeReady = false;
  Serial.println();
  Serial.println("Sending STOP to Mega...");
  MegaSerial.println("STOP");

  recording = false;
  playing = false;
  playbackStartupHold = false;
  playbackFirstTargetSent = false;
  playbackStartupTargetTime = 0;
  playbackStartupRetries = 0;
  resting = false;
  currentSet = 0;
  currentRep = 0;

  cancelAllPrompts();

  if (wasPlaying)
  {
    freePlayBuffer();
  }

  if (wasRecording && samplesJustRecorded > 0)
  {
    Serial.println();
    Serial.println("====================================");
    Serial.print(" Recorded ");
    Serial.print(samplesJustRecorded);
    Serial.println(" samples. Use the app (GETDATA) to fetch and save it.");
    Serial.println("====================================");
  }
}

void cancelAllPrompts()
{
  waitingForPlayMode     = false;
  waitingForThreshold    = false;
  waitingForSetsRepsRest = false;
}


// ============================================================
// FREE THE UPLOADED PLAYBACK BUFFER
// ============================================================

void freePlayBuffer()
{
  if (playBuffer != nullptr)
  {
    free(playBuffer);
    playBuffer = nullptr;
  }
  playBufferCount = 0;
  activeBuffer = nullptr;
  activeCount = 0;
}


// ============================================================
// SEND RECORDED DATA TO THE PHONE (GETDATA)
// ============================================================

void startSendRecordedData()
{
  sendingData = true;
  sendIndex = 0;
  sendSeq = 0;
  sendRetries = 0;
  lastSentBatchCount = 0;
  lastSentPacket = "";

  sendNextDataPacket();
}

void sendNextDataPacket()
{
  if (!sendingData) return;

  if (sendIndex >= recordCount)
  {
    bleNotify("DATA_END," + String(recordCount));
    sendingData = false;
    return;
  }

  String batch = "";
  int inBatch = 0;
  int i = sendIndex;

  while (i < recordCount && inBatch < SEND_BATCH)
  {
    if (inBatch > 0) batch += ";";
    batch += String(recordBuffer[i].weight1, 3); batch += ",";
    batch += String(recordBuffer[i].weight2, 3); batch += ",";
    batch += String(recordBuffer[i].weight3, 3); batch += ",";
    batch += String(recordBuffer[i].position1); batch += ",";
    batch += String(recordBuffer[i].position2); batch += ",";
    batch += String(recordBuffer[i].position3);
    inBatch++;
    i++;
  }

  lastSentBatchCount = inBatch;
  lastSentPacket = "D," + String(sendSeq) + "," + batch;

  bleNotify(lastSentPacket);
  lastSendTime = millis();
}

// ============================================================
// PLAYBACK STARTUP TIMEOUT / RETRY
// ============================================================
void handlePlaybackStartupTimeout()
{
  if (!playing || !playbackStartupHold) return;
  if (!playbackFirstTargetSent) return;
  if (activeBuffer == nullptr || activeCount <= 0) return;
  if (playbackStartupTargetTime == 0) return;

  if (millis() - playbackStartupTargetTime < PLAY_STARTUP_TIMEOUT_MS)
    return;

  Serial.println();
  Serial.println("====================================");
  Serial.println("PLAYBACK STARTUP TIMEOUT");
  Serial.println("No PLAY_STARTUP_DONE received");

  if (playbackStartupRetries < MAX_PLAY_STARTUP_RETRIES)
  {
    playbackStartupRetries++;

    Serial.print("Retry ");
    Serial.print(playbackStartupRetries);
    Serial.print("/");
    Serial.println(MAX_PLAY_STARTUP_RETRIES);

    MegaSerial.print("TARGET,");
    MegaSerial.print(activeBuffer[0].position1); MegaSerial.print(",");
    MegaSerial.print(activeBuffer[0].position2); MegaSerial.print(",");
    MegaSerial.println(activeBuffer[0].position3);

    playbackStartupTargetTime = millis();
    Serial.println("====================================");
    return;
  }

  Serial.println("PLAYBACK STARTUP FAILED - stopping playback");
  Serial.println("====================================");

  MegaSerial.println("STOP");
  playing = false;
  playbackStartupHold = false;
  playbackFirstTargetSent = false;
  playbackStartupTargetTime = 0;
  playbackStartupRetries = 0;
  resting = false;

  bleNotify("ERR:PLAYBACK_STARTUP_TIMEOUT");
  freePlayBuffer();
}


void handleDataSendTimeout()
{
  if (!sendingData) return;
  if (millis() - lastSendTime < ACK_TIMEOUT_MS) return;

  sendRetries++;

  if (sendRetries > MAX_SEND_RETRIES)
  {
    Serial.println("GETDATA transfer timed out - no ACK after max retries.");
    bleNotify("ERR:TRANSFER_TIMEOUT");
    sendingData = false;
    return;
  }

  Serial.print("No ACK for seq "); Serial.print(sendSeq);
  Serial.print(", resending (retry "); Serial.print(sendRetries); Serial.println(")");

  bleNotify(lastSentPacket);
  lastSendTime = millis();
}


// ============================================================
// UPLOAD HANDLING (phone -> ESP)
// ============================================================

void handleUploadBegin(String cmd)
{
  int comma = cmd.indexOf(',');
  int count = (comma < 0) ? 0 : cmd.substring(comma + 1).toInt();

  if (count <= 0)
  {
    bleNotify("ERR:BAD_COUNT");
    return;
  }

  if (playing)
  {
    bleNotify("ERR:BUSY_PLAYING");
    return;
  }

  freePlayBuffer();

  playBuffer = (RecordData *)ps_malloc(count * sizeof(RecordData));
  if (playBuffer == nullptr) playBuffer = (RecordData *)malloc(count * sizeof(RecordData));

  if (playBuffer == nullptr)
  {
    bleNotify("ERR:NOMEM");
    return;
  }

  uploadInProgress = true;
  uploadExpectedCount = count;
  uploadReceivedCount = 0;

  bleNotify("UPLOAD_READY");
}

int splitCSV(String input, String out[], int maxTokens);

void parseAndStoreSample(String s, int idx)
{
  String t[6];
  int n = splitCSV(s, t, 6);
  if (n < 6) return;

  playBuffer[idx].weight1   = t[0].toFloat();
  playBuffer[idx].weight2   = t[1].toFloat();
  playBuffer[idx].weight3   = t[2].toFloat();
  playBuffer[idx].position1 = t[3].toInt();
  playBuffer[idx].position2 = t[4].toInt();
  playBuffer[idx].position3 = t[5].toInt();
}

void handleUploadChunk(String cmd)
{
  if (!uploadInProgress || playBuffer == nullptr) return;

  String body = cmd.substring(2);   // strip "U,"

  int start = 0;
  while (start < (int)body.length() && uploadReceivedCount < uploadExpectedCount)
  {
    int semi = body.indexOf(';', start);
    String sample = (semi < 0) ? body.substring(start) : body.substring(start, semi);

    parseAndStoreSample(sample, uploadReceivedCount);
    uploadReceivedCount++;

    if (semi < 0) break;
    start = semi + 1;
  }
}

void handleUploadEnd()
{
  uploadInProgress = false;

  if (uploadReceivedCount != uploadExpectedCount)
  {
    bleNotify("ERR:COUNT_MISMATCH," + String(uploadReceivedCount) + "/" + String(uploadExpectedCount));
    freePlayBuffer();
    return;
  }

  playBufferCount = uploadReceivedCount;
  bleNotify("UPLOAD_OK," + String(playBufferCount));
}


// ============================================================
// PLAY (just-recorded live buffer) - Serial path only
// ============================================================

void askPlaybackMode();

void playLiveRecording()
{
  if (recordCount == 0)
  {
    Serial.println();
    Serial.println("No recorded data! Record something first.");
    return;
  }

  activeBuffer = recordBuffer;
  activeCount  = recordCount;

  askPlaybackMode();
}


// ============================================================
// PLAYBACK MODE + THRESHOLD + SETS/REPS/REST SELECTION (Serial)
// ============================================================

void askPlaybackMode()
{
  if (activeCount == 0)
  {
    Serial.println("Nothing to play.");
    return;
  }

  Serial.println();
  Serial.println("====================================");
  Serial.println(" SELECT PLAYBACK MODE");
  Serial.println("====================================");
  Serial.println("1 / passive");
  Serial.println("2 / assistive   (default 1.0 kg)");
  Serial.println("3 / resistive   (default 2.5 kg)");
  Serial.println("4 / triggered   (default 1.5 kg)");
  Serial.println("------------------------------------");
  Serial.println("Shortcuts (skip later prompts):");
  Serial.println("  passive,<sets>,<reps>,<restSec>");
  Serial.println("  assistive,<thresholdKg>,<sets>,<reps>,<restSec>");
  Serial.println("====================================");

  waitingForPlayMode = true;
}

int splitCSV(String input, String out[], int maxTokens)
{
  int count = 0;
  int start = 0;

  while (count < maxTokens)
  {
    int comma = input.indexOf(',', start);
    String piece;

    if (comma < 0)
    {
      piece = input.substring(start);
      piece.trim();
      out[count++] = piece;
      break;
    }

    piece = input.substring(start, comma);
    piece.trim();
    out[count++] = piece;
    start = comma + 1;
  }

  return count;
}

void applySetsRepsRest(String setsStr, String repsStr, String restStr)
{
  int s = setsStr.length() ? setsStr.toInt() : 1;
  int r = repsStr.length()  ? repsStr.toInt()  : 1;
  int t = restStr.length()  ? restStr.toInt()  : 0;

  if (s < 1) s = 1;
  if (r < 1) r = 1;
  if (t < 0) t = 0;

  totalSets   = s;
  repsPerSet  = r;
  restSeconds = t;
}

void storeModeThresholds(const String &mode, const float v[6]);
void beginPlaybackSession();
void askSetsRepsRest();

void handlePlayModeInput(String rawInput)
{
  waitingForPlayMode = false;

  String tokens[5];
  int tokenCount = splitCSV(rawInput, tokens, 5);

  String mode = tokens[0];
  mode.toLowerCase();

  bool isPassive   = (mode == "1" || mode == "passive");
  bool isAssistive = (mode == "2" || mode == "assistive");
  bool isResistive = (mode == "3" || mode == "resistive");
  bool isTriggered = (mode == "4" || mode == "triggered");

  if (!isPassive && !isAssistive && !isResistive && !isTriggered)
  {
    Serial.println();
    Serial.println("Invalid mode! Choose 1-4.");
    waitingForPlayMode = true;
    return;
  }

  if (isPassive)
  {
    pendingMegaModeStr = "PASSIVE";

    if (tokenCount >= 4)
    {
      applySetsRepsRest(tokens[1], tokens[2], tokens[3]);
      beginPlaybackSession();
      return;
    }

    askSetsRepsRest();
    return;
  }

  if (isAssistive)      { pendingMegaModeStr = "ASSISTIVE";  pendingDefaultThreshold = 1.0; }
  else if (isResistive) { pendingMegaModeStr = "RESISTIVE";  pendingDefaultThreshold = 2.5; }
  else                  { pendingMegaModeStr = "TRIGGERED";  pendingDefaultThreshold = 1.5; }

  if (tokenCount >= 5)
  {
    activeThreshold = tokens[1].toFloat();
    float legacyValues[6] = {activeThreshold,activeThreshold,activeThreshold,activeThreshold,activeThreshold,activeThreshold};
    storeModeThresholds(pendingMegaModeStr, legacyValues);
    applySetsRepsRest(tokens[2], tokens[3], tokens[4]);
    beginPlaybackSession();
    return;
  }

  Serial.println();
  Serial.print("Enter threshold in kg (default ");
  Serial.print(pendingDefaultThreshold);
  Serial.println("kg), or press enter for default:");

  waitingForThreshold = true;
}

void handleThresholdInput(String input)
{
  input.trim();

  float threshold = (input.length() == 0) ? pendingDefaultThreshold : input.toFloat();

  waitingForThreshold = false;
  activeThreshold = threshold;
  float legacyValues[6] = {threshold,threshold,threshold,threshold,threshold,threshold};
  storeModeThresholds(pendingMegaModeStr, legacyValues);

  Serial.println();
  Serial.print("Playback mode: ");
  Serial.print(pendingMegaModeStr);
  Serial.print("  threshold: ");
  Serial.print(threshold);
  Serial.println(" kg");

  askSetsRepsRest();
}

void askSetsRepsRest()
{
  Serial.println();
  Serial.println("====================================");
  Serial.println(" SETS / REPETITIONS / REST");
  Serial.println("====================================");
  Serial.println("Enter as: sets,repetitions,restSeconds");
  Serial.println("Press enter for default (1,1,0):");

  waitingForSetsRepsRest = true;
}

void handleSetsRepsRestInput(String input)
{
  waitingForSetsRepsRest = false;

  String tokens[3];
  int n = splitCSV(input, tokens, 3);

  String setsStr = (n >= 1) ? tokens[0] : "";
  String repsStr = (n >= 2) ? tokens[1] : "";
  String restStr = (n >= 3) ? tokens[2] : "";

  applySetsRepsRest(setsStr, repsStr, restStr);
  beginPlaybackSession();
}

void sendPlayCommand();

void beginPlaybackSession()
{
  activeMegaModeStr = pendingMegaModeStr;

  currentSet = 1;
  currentRep = 1;
  resting = false;

  Serial.println();
  Serial.println("====================================");
  Serial.print(" STARTING PLAYBACK - ");
  Serial.println(activeMegaModeStr);
  Serial.print(" Sets: ");      Serial.print(totalSets);
  Serial.print("  Reps/set: "); Serial.print(repsPerSet);
  Serial.print("  Rest: ");     Serial.print(restSeconds);
  Serial.println("s");
  Serial.println("====================================");

  sendPlayCommand();
}

void sendModePlayToMega();

void sendPlayCommand()
{
  sendModePlayToMega();
}


// ============================================================
// CLEAR
// ============================================================

void clearMemory()
{
  if (recording || playing)
  {
    Serial.println();
    Serial.println("Cannot clear while recording/playing. Send 'stop' first.");
    return;
  }

  recordCount = 0;
  playIndex   = 0;

  freePlayBuffer();

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CLEARED - live buffer + uploaded motion reset");
  Serial.println("====================================");
}


// ============================================================
// HANDLE RECORD
// ============================================================

void handleRecord()
{
  if (!recording) return;

  if (millis() - lastRecordTime >= RECORD_INTERVAL)
  {
    lastRecordTime += RECORD_INTERVAL;

    float c1, c2, c3;
    getCompensatedWeights(c1, c2, c3);

    MegaSerial.print("DATA,");
    MegaSerial.print(c1, 3); MegaSerial.print(",");
    MegaSerial.print(c2, 3); MegaSerial.print(",");
    MegaSerial.println(c3, 3);

    if (recordCount < actualMaxSamples)
    {
      recordBuffer[recordCount].weight1 = c1;
      recordBuffer[recordCount].weight2 = c2;
      recordBuffer[recordCount].weight3 = c3;
      recordBuffer[recordCount].position1 = motorPosition1;
      recordBuffer[recordCount].position2 = motorPosition2;
      recordBuffer[recordCount].position3 = motorPosition3;
      recordCount++;
    }
    else
    {
      Serial.print("RECORD BUFFER FULL! (");
      Serial.print(actualMaxSamples);
      Serial.println(" sample capacity reached)");
      stopRecording();
    }
  }
}


// ============================================================
// HANDLE PLAYBACK
// ============================================================

bool forceGatedPlaybackMode()
{
  return (activeMegaModeStr == "ASSISTIVE" ||
          activeMegaModeStr == "RESISTIVE" ||
          activeMegaModeStr == "TRIGGERED");
}

const int PLAYBACK_LOOKAHEAD = 6;

bool axisWaypointPassed(long currentPosition, long previousPoint, long waypoint)
{
  if (waypoint > previousPoint) return currentPosition >= waypoint;
  if (waypoint < previousPoint) return currentPosition <= waypoint;
  return true;
}

bool forceGatedWaypointPassed(int index)
{
  if (index <= 0 || index >= activeCount) return false;

  return
    axisWaypointPassed(
      motorPosition1,
      activeBuffer[index - 1].position1,
      activeBuffer[index].position1) &&
    axisWaypointPassed(
      motorPosition2,
      activeBuffer[index - 1].position2,
      activeBuffer[index].position2) &&
    axisWaypointPassed(
      motorPosition3,
      activeBuffer[index - 1].position3,
      activeBuffer[index].position3);
}

int directionOf(long a, long b)
{
  if (b > a) return 1;
  if (b < a) return -1;
  return 0;
}

bool axisHasDirectionReversal(int index)
{
  if (index <= 1 || index >= activeCount - 1) return false;

  int d1 = directionOf(activeBuffer[index - 1].position1, activeBuffer[index].position1);
  int d2 = directionOf(activeBuffer[index].position1, activeBuffer[index + 1].position1);
  if (d1 != 0 && d2 != 0 && d1 != d2) return true;

  d1 = directionOf(activeBuffer[index - 1].position2, activeBuffer[index].position2);
  d2 = directionOf(activeBuffer[index].position2, activeBuffer[index + 1].position2);
  if (d1 != 0 && d2 != 0 && d1 != d2) return true;

  d1 = directionOf(activeBuffer[index - 1].position3, activeBuffer[index].position3);
  d2 = directionOf(activeBuffer[index].position3, activeBuffer[index + 1].position3);
  if (d1 != 0 && d2 != 0 && d1 != d2) return true;

  return false;
}

int getSmoothTargetIndex(int startIndex)
{
  if (startIndex >= activeCount) return activeCount - 1;

  int target = startIndex + PLAYBACK_LOOKAHEAD;
  if (target >= activeCount)
    target = activeCount - 1;

  for (int i = startIndex; i < target; i++)
  {
    if (axisHasDirectionReversal(i))
    {
      target = i;
      break;
    }
  }

  return target;
}

void onRepetitionComplete();

void handlePlayback()
{
  if (!playing) return;

  if (playIndex >= activeCount)
  {
    onRepetitionComplete();
    return;
  }

  bool forceGated = forceGatedPlaybackMode();

  if (!playbackStartupHold && forceGated && playIndex < activeCount)
  {
    if (forceGatedWaypointPassed(playIndex))
    {
      playIndex++;

      if (playIndex >= activeCount)
      {
        onRepetitionComplete();
        return;
      }
    }
  }

  if (millis() - lastPlayTime >= PLAY_INTERVAL)
  {
    lastPlayTime += PLAY_INTERVAL;

    float c1, c2, c3;
    getCompensatedWeights(c1, c2, c3);

    MegaSerial.print("DATA,");
    MegaSerial.print(c1, 3); MegaSerial.print(",");
    MegaSerial.print(c2, 3); MegaSerial.print(",");
    MegaSerial.println(c3, 3);

    if (playbackStartupHold)
    {
      if (!playbackFirstTargetSent)
      {
        MegaSerial.print("TARGET,");
        MegaSerial.print(activeBuffer[0].position1); MegaSerial.print(",");
        MegaSerial.print(activeBuffer[0].position2); MegaSerial.print(",");
        MegaSerial.println(activeBuffer[0].position3);

        playbackFirstTargetSent = true;
        playbackStartupTargetTime = millis();
        playbackStartupRetries = 0;

        Serial.print("PLAYBACK STARTUP TARGET SENT: ");
        Serial.print(activeBuffer[0].position1); Serial.print(",");
        Serial.print(activeBuffer[0].position2); Serial.print(",");
        Serial.println(activeBuffer[0].position3);
      }

      return;
    }

    int targetIdx = playIndex;
    if (forceGated)
    {
      targetIdx = getSmoothTargetIndex(playIndex);
    }

    MegaSerial.print("TARGET,");
    MegaSerial.print(activeBuffer[targetIdx].position1); MegaSerial.print(",");
    MegaSerial.print(activeBuffer[targetIdx].position2); MegaSerial.print(",");
    MegaSerial.println(activeBuffer[targetIdx].position3);

    if (!forceGated) playIndex++;
  }
}


// ============================================================
// SETS / REPS / REST STATE MACHINE
// ============================================================

void onRepetitionComplete()
{
  MegaSerial.println("PLAY_DONE");
  playing = false;

  bleNotify("REP_DONE," + String(currentRep) + "," + String(repsPerSet) +
             "," + String(currentSet) + "," + String(totalSets));

  bool setFinished = (currentRep >= repsPerSet);

  if (!setFinished)
  {
    currentRep++;
    sendPlayCommand();
    return;
  }

  bool allSetsFinished = (currentSet >= totalSets);

  if (allSetsFinished)
  {
    resting = false;
    bleNotify("ALL_COMPLETE");
    freePlayBuffer();
    return;
  }

  currentSet++;
  currentRep = 1;
  resting = true;
  restStartTime = millis();

  bleNotify("RESTING," + String(currentSet) + "," + String(totalSets) + "," + String(restSeconds));
}

void handleRest()
{
  if (!resting) return;

  if (millis() - restStartTime >= (unsigned long)restSeconds * 1000UL)
  {
    resting = false;
    bleNotify("SET_STARTED," + String(currentSet) + "," + String(totalSets));
    sendPlayCommand();
  }
}


// ============================================================
// ANKLE MOMENT SESSION STATE MACHINE
// ============================================================

void startAnkleRepetition()
{
  if (!ankleMomentActive || ankleMomentResting) return;

  MegaSerial.print("ANKLE_START,");
  MegaSerial.println(ankleAngleDegrees, 2);
}

void onAnkleRepetitionComplete()
{
  if (!ankleMomentActive) return;

  bleNotify("ANKLE_REP_DONE," + String(ankleCurrentRep) + "," +
            String(ankleRepsPerSet) + "," +
            String(ankleCurrentSet) + "," +
            String(ankleTotalSets));

  if (ankleCurrentRep < ankleRepsPerSet)
  {
    ankleCurrentRep++;
    startAnkleRepetition();
    return;
  }

  if (ankleCurrentSet >= ankleTotalSets)
  {
    ankleMomentActive = false;
    ankleMomentResting = false;
    bleNotify("ANKLE_COMPLETE");
    return;
  }

  ankleCurrentSet++;
  ankleCurrentRep = 1;
  ankleMomentResting = true;
  ankleRestStartTime = millis();

  bleNotify("ANKLE_RESTING," + String(ankleCurrentSet) + "," +
            String(ankleTotalSets) + "," + String(ankleRestSeconds));
}

void handleAnkleMoment()
{
  if (!ankleMomentActive || !ankleMomentResting) return;

  if (millis() - ankleRestStartTime >=
      (unsigned long)ankleRestSeconds * 1000UL)
  {
    ankleMomentResting = false;
    bleNotify("ANKLE_SET_STARTED," + String(ankleCurrentSet) + "," +
              String(ankleTotalSets));
    startAnkleRepetition();
  }
}


bool validSixThresholds(const float v[6])
{
  for(int i=0;i<6;i++) if(!isfinite(v[i]) || v[i]<=0.0f || v[i]>50.0f) return false;
  return true;
}

void storeModeThresholds(const String &mode, const float v[6])
{
  float *dst = mode=="ASSISTIVE" ? assistThresholds : mode=="RESISTIVE" ? resistThresholds : triggeredThresholds;
  for(int i=0;i<6;i++) dst[i]=v[i];
}

void sendModePlayToMega()
{
  if(activeMegaModeStr=="PASSIVE")
  {
    MegaSerial.println("PLAY,PASSIVE," + String(globalSpeedFactor,2));
    return;
  }
  float *v=activeMegaModeStr=="ASSISTIVE" ? assistThresholds : activeMegaModeStr=="RESISTIVE" ? resistThresholds : triggeredThresholds;
  MegaSerial.print("PLAY,"); MegaSerial.print(activeMegaModeStr);
  for(int i=0;i<6;i++){ MegaSerial.print(","); MegaSerial.print(v[i],3); }
  MegaSerial.print(","); MegaSerial.println(globalSpeedFactor,2);
}

// ============================================================
// BLE COMMAND HANDLER
// ============================================================

void handleBleCommand(String cmd)
{
  cmd.trim();

  // ---------------- LUT_START (record a new LUT live) ----------------
  if (cmd == "LUT_START" || cmd == "LUT_LOAD_BEGIN")
  {
    if (therapyModeActive() || calibrationBusy())
    {
      bleNotify("ERR:BUSY");
      return;
    }

    if (!robotAtHome())
    {
      bleNotify("ERR:NOT_AT_HOME");
      return;
    }

    if (!hx711Alive())
    {
      Serial.print("HX711 last sample age (ms): ");
      for (int i = 0; i < 3; i++)
      {
        Serial.print(lastReadMs[i] == 0 ? -1L : (long)(millis() - lastReadMs[i]));
        Serial.print(i < 2 ? ", " : "\n");
      }
      Serial.println("(-1 = channel has never produced a sample: check wiring/pins/power)");
      bleNotify("ERR:HX711_NOT_READY");
      return;
    }

    pendingTare = (cmd == "LUT_START") ? TARE_FOR_RECORD : TARE_FOR_LOAD;
    bleNotify("TARE_PENDING");
    return;
  }

  // ---------------- SAVED LUT TRANSFER ----------------
  if (cmd == "LUT_INFO")
  {
    bleNotify("LUT_INFO," + String(gravityLUTValid ? 1 : 0) + "," +
              String(GRAVITY_LUT_SIZE) + "," + String(GRAVITY_LUT_STEP) + "," +
              String(GRAVITY_LUT_LIMIT) + "," + String(patientCalibrationValid ? 1 : 0));
    return;
  }

  if (cmd.startsWith("LUT_GET,"))
  {
    if (gravityLUTRecording || gravityLUTLoading || pendingTare != TARE_NONE)
    {
      bleNotify("ERR:BUSY");
      return;
    }
    sendGravityLUTRows(cmd.substring(String("LUT_GET,").length()));
    return;
  }

  if (cmd.startsWith("LUT_ROWS,"))
  {
    receiveGravityLUTRows(cmd.substring(String("LUT_ROWS,").length()));
    return;
  }

  if (cmd == "LUT_LOAD_END")
  {
    finishGravityLUTLoad();
    return;
  }

  // ---------------- PATIENT_CALIBRATE ----------------
  if (cmd == "PATIENT_CALIBRATE")
  {
    if (therapyModeActive() || calibrationBusy())
    {
      bleNotify("ERR:BUSY");
      return;
    }

    if (!gravityLUTValid)
    {
      bleNotify("ERR:LINKAGE_LUT_REQUIRED");
      return;
    }

    if (labs(motorPosition2) > HOME_TOLERANCE_M2)
    {
      bleNotify("ERR:Z_NOT_LEVEL");
      return;
    }

    if (!hx711Alive())
    {
      bleNotify("ERR:HX711_NOT_READY");
      return;
    }

    patientCalibrationValid = false;
    patientCalibrationPending = true;
    patientCalSumX = 0.0f;
    patientCalSumZ = 0.0f;
    patientCalSampleCount = 0;
    for (int i = 0; i < 3; i++) patientCalLastReadMs[i] = lastReadMs[i];

    Serial.println("PATIENT CALIBRATION STARTED");
    Serial.println("Keep patient hand/leg relaxed and still at the start position.");
    bleNotify("PATIENT_CAL_PENDING");
    return;
  }

  // ---------------- POSITIONING ----------------
  if (cmd == "MOVE_HOME" || cmd.startsWith("MOVE_XYZ,"))
  {
    if (therapyModeActive() || calibrationBusy())
    {
      bleNotify("ERR:BUSY");
      return;
    }

    String megaCommand = "MOVE_HOME";
    if (cmd.startsWith("MOVE_XYZ,"))
    {
      float xyz[3];
      if (parseFloatList(cmd.substring(String("MOVE_XYZ,").length()), xyz, 3) != 3)
      {
        bleNotify("ERR:MOVE_FORMAT");
        return;
      }
      megaCommand = "MOVE_XYZ," + String(xyz[0], 2) + "," + String(xyz[1], 2) + "," +
                    String(xyz[2], 2);
    }

    positionMoveActive = true;
    positionMoveStartedMs = millis();
    MegaSerial.println(megaCommand);
    return;
  }

  if (cmd == "MOVE_STOP")
  {
    MegaSerial.println("MOVE_STOP");
    return;
  }

  if (cmd == "HOME")
  {
    recording = false;
    playing = false;
    resting = false;
    freeMode = false;
    freeModeReady = false;

    currentSet = 0;
    currentRep = 0;
    ankleMomentActive = false;
    ankleMomentResting = false;

    positionMoveActive = false;
    waitingForHomeConfirmation = true;

    Serial.println();
    Serial.println("====================================");
    Serial.println(" HOME command received from phone");
    Serial.println(" Sending HOME to Mega...");
    Serial.println("====================================");

    MegaSerial.println("HOME");

    return;
  }

  if (cmd == "PING")
  {
    bleNotify("OK");
    return;
  }


  // ---------------- ANKLE MOMENT ----------------
  if (cmd.startsWith("ANKLE_START,"))
  {
    if (recording || playing || freeMode || strengthTestActive ||
        elasticModeActive || trajectoryModeActive || ankleMomentActive ||
        uploadInProgress || sendingData)
    {
      bleNotify("ERR:BUSY");
      return;
    }

    String parts[5];
    int n = splitCSV(cmd.substring(String("ANKLE_START,").length()), parts, 5);

    if (n != 4)
    {
      bleNotify("ERR:BAD_PARAMS");
      return;
    }

    float angle = parts[0].toFloat();
    int sets = parts[1].toInt();
    int reps = parts[2].toInt();
    int rest = parts[3].toInt();

    if (angle <= 0.0f || angle > 90.0f || sets <= 0 || reps <= 0 || rest < 0)
    {
      bleNotify("ERR:BAD_PARAMS");
      return;
    }

    ankleMomentActive = true;
    ankleMomentResting = false;
    ankleAngleDegrees = angle;
    ankleTotalSets = sets;
    ankleRepsPerSet = reps;
    ankleRestSeconds = rest;
    ankleCurrentSet = 1;
    ankleCurrentRep = 1;

    startAnkleRepetition();
    return;
  }

  if (cmd == "ANKLE_STOP")
  {
    ankleMomentActive = false;
    ankleMomentResting = false;
    MegaSerial.println("ANKLE_STOP");
    return;
  }

  // ---------------- TRAJECTORY MODE ----------------

  if (cmd == "TRAJ_BEGIN")
  {
    if (strengthTestActive || elasticModeActive || recording || playing ||
        freeMode || ankleMomentActive || uploadInProgress || sendingData)
    {
      bleNotify("ERR:BUSY");
      return;
    }

    trajectoryModeActive = true;
    trajectoryConfigReceived = false;
    trajectoryConfigWaitingMegaAck = false;
    trajectoryResting = false;
    trajectoryRestartPending = false;
    trajectoryControlMode = "PASSIVE";
    trajectoryControlThreshold = 1.0f;
    trajectoryTotalSets = 1;
    trajectoryRepsPerSet = 1;
    trajectoryRestSeconds = 0;
    trajectoryCurrentSet = 1;
    trajectoryCurrentRep = 1;

    Serial.println("TRAJECTORY: BEGIN -> Mega");
    MegaSerial.println("TRAJ_BEGIN");
    return;
  }

  if (cmd.startsWith("TRAJ_POINT,"))
  {
    if (!trajectoryModeActive || trajectoryResting)
    {
      bleNotify("ERR:TRAJ_NOT_STARTED");
      return;
    }

    if (trajectoryConfigReceived)
    {
      bleNotify("ERR:TRAJ_CONFIG_ALREADY_SET");
      return;
    }

    MegaSerial.println(cmd);
    return;
  }

  if (cmd.startsWith("TRAJ_CONFIG,"))
  {
    if(!trajectoryModeActive || trajectoryResting){ bleNotify("ERR:TRAJ_NOT_STARTED"); return; }
    // A config that is still waiting for the Mega's ACK may be re-sent
    // (retry). Only an already-confirmed config is rejected.
    if (trajectoryConfigReceived)
    {
      Serial.print("TRAJ_CONFIG rejected: received=");
      Serial.print(trajectoryConfigReceived ? "true" : "false");
      Serial.print(", waitingForMegaAck=");
      Serial.println(trajectoryConfigWaitingMegaAck ? "true" : "false");
      bleNotify("ERR:TRAJ_CONFIG_ALREADY_SET");
      return;
    }

    String p[11]; int n=splitCSV(cmd.substring(String("TRAJ_CONFIG,").length()),p,11);
    String mode="PASSIVE"; float v[6]={1,1,1,1,1,1}; float sp=globalSpeedFactor;
    int sets=1,reps=1,rest=0;
    if(n==3)
    {
      sets=p[0].toInt(); reps=p[1].toInt(); rest=p[2].toInt();
    }
    else if(n==5)
    {
      mode=p[0]; mode.trim(); mode.toUpperCase();
      float legacy=p[1].toFloat();
      for(int i=0;i<6;i++) v[i]=legacy;
      sets=p[2].toInt(); reps=p[3].toInt(); rest=p[4].toInt();
    }
    else if(n==11)
    {
      mode=p[0]; mode.trim(); mode.toUpperCase();
      for(int i=0;i<6;i++) v[i]=p[i+1].toFloat();
      sp=p[7].toFloat(); sets=p[8].toInt(); reps=p[9].toInt(); rest=p[10].toInt();
    }
    else { bleNotify("ERR:TRAJ_CONFIG_FORMAT"); return; }

    if(mode!="PASSIVE" && mode!="ASSISTIVE" && mode!="RESISTIVE" && mode!="TRIGGERED") { bleNotify("ERR:TRAJ_BAD_MODE"); return; }
    if((mode!="PASSIVE" && !validSixThresholds(v)) || !isfinite(sp) || sp<GLOBAL_SPEED_MIN || sp>GLOBAL_SPEED_MAX || sets<1 || reps<1 || rest<0)
    { bleNotify("ERR:TRAJ_BAD_CONFIG"); return; }
    if(mode!="PASSIVE") storeModeThresholds(mode,v);
    globalSpeedFactor=sp;
    trajectoryControlMode=mode;
    trajectoryControlThreshold=(mode=="PASSIVE")?1.0f:v[0];
    trajectoryTotalSets=sets; trajectoryRepsPerSet=reps; trajectoryRestSeconds=rest;
    trajectoryCurrentSet=1; trajectoryCurrentRep=1; trajectoryResting=false;

    String forwardCmd="TRAJ_CONFIG,"+mode;
    for(int i=0;i<6;i++){ forwardCmd += "," + String(v[i],3); }
    forwardCmd += "," + String(sp,2) + "," + String(sets) + "," + String(reps) + "," + String(rest);
    trajectoryConfigWaitingMegaAck=true;
    trajectoryConfigSentMs=millis();
    MegaSerial.println(forwardCmd);
    Serial.println("TRAJECTORY CONFIG -> " + forwardCmd);
    return;
  }

  if (cmd == "TRAJ_RUN")
  {
    if (!trajectoryModeActive)
    {
      bleNotify("ERR:TRAJ_NOT_STARTED");
      return;
    }

    if (!trajectoryConfigReceived)
    {
      bleNotify("ERR:TRAJ_CONFIG_REQUIRED");
      return;
    }

    if (trajectoryResting)
    {
      bleNotify("ERR:TRAJ_RESTING");
      return;
    }

    MegaSerial.println("TRAJ_RUN");
    return;
  }

  if (cmd == "TRAJ_STOP")
  {
    trajectoryModeActive = false;
    trajectoryConfigReceived = false;
    trajectoryConfigWaitingMegaAck = false;
    trajectoryResting = false;
    trajectoryRestartPending = false;

    MegaSerial.println("TRAJ_STOP");
    return;
  }

  // ---- ACK for the GETDATA flow-control state machine ----
  if (cmd.startsWith("ACK,"))
  {
    if (!sendingData) return;

    int seq = cmd.substring(4).toInt();

    if (seq == sendSeq)
    {
      sendIndex += lastSentBatchCount;
      sendSeq++;
      sendRetries = 0;
      sendNextDataPacket();
    }

    return;
  }

  if (sendingData &&
      (cmd == "RECORD" || cmd == "CLEARRECORD" || cmd == "GETDATA" || cmd == "CLEAR"))
  {
    bleNotify("ERR:BUSY_SENDING");
    return;
  }

  if ((strengthTestActive || elasticModeActive) &&
      (cmd == "RECORD" || cmd.startsWith("FREE,") || cmd == "GETDATA" ||
       cmd.startsWith("UPLOAD_BEGIN,") || cmd.startsWith("PLAYUPLOADED:") ||
       cmd == "STRENGTH_START" ))
  {
    bleNotify("ERR:BUSY_STRENGTH_TEST");
    return;
  }

  // ---------------- ELASTIC MODE ----------------

  if (cmd.startsWith("ELASTIC,"))
  {
    String tokens[2];
    int n = splitCSV(cmd.substring(8), tokens, 2);

    if (n < 2)
    {
      bleNotify("ERR:BAD_PARAMS");
      return;
    }

    float initialThreshold = tokens[0].toFloat();
    float incrementKg = tokens[1].toFloat();

    if (initialThreshold <= 0 || incrementKg < 0)
    {
      bleNotify("ERR:BAD_THRESHOLD");
      return;
    }

    strengthTestActive = false;
    recording = false;
    playing = false;
    freeMode = false;
    freeModeReady = false;
    resting = false;

    elasticModeActive = true;
    lastStrengthSendTime = millis();

    Serial.println();
    Serial.println("====================================");
    Serial.println(" ELASTIC MODE START");
    Serial.println("====================================");

    MegaSerial.print("ELASTIC,");
    MegaSerial.print(initialThreshold, 3);
    MegaSerial.print(",");
    MegaSerial.println(incrementKg, 3);

    return;
  }

  if (cmd == "ELASTIC_STOP")
  {
    elasticModeActive = false;

    Serial.println();
    Serial.println("====================================");
    Serial.println(" ELASTIC MODE STOP");
    Serial.println("====================================");

    MegaSerial.println("ELASTIC_STOP");
    bleNotify("ELASTIC_STOPPED");

    return;
  }

  if (cmd == "STRENGTH_START")
  {
    if (recording || freeMode || uploadInProgress || sendingData)
    {
      bleNotify("ERR:BUSY");
      return;
    }

    strengthTestActive = true;
    printCompensationDebug("ISOMETRIC_START", true);
    lastStrengthSendTime = millis();

    Serial.println();
    Serial.println("====================================");
    Serial.println(" STRENGTH TEST START (motors static)");
    Serial.println("====================================");

    bleNotify("STRENGTH_STARTED");
    return;
  }

  if (cmd == "STRENGTH_STOP")
  {
    strengthTestActive = false;

    Serial.println();
    Serial.println("====================================");
    Serial.println(" STRENGTH TEST STOP");
    Serial.println("====================================");

    bleNotify("STRENGTH_STOPPED");
    return;
  }

  // ============================================================
  // FREE MODE
  // FREE,M1_FWD,M1_BWD,M2_FWD,M2_BWD,M3_FWD,M3_BWD,MODE,X,Y,Z
  // ============================================================

  if (cmd.startsWith("FREE,"))
  {
    String tokens[10];
    int n = splitCSV(cmd.substring(5), tokens, 10);

    if (n != 10)
    {
      bleNotify("ERR:BAD_FREE_PARAMS");
      return;
    }

    float m1Forward = tokens[0].toFloat();
    float m1Backward = tokens[1].toFloat();
    float m2Forward = tokens[2].toFloat();
    float m2Backward = tokens[3].toFloat();
    float m3Forward = tokens[4].toFloat();
    float m3Backward = tokens[5].toFloat();
    String mode = tokens[6];
    float xLimit = tokens[7].toFloat();
    float yLimit = tokens[8].toFloat();
    float zLimit = tokens[9].toFloat();

    mode.trim();
    mode.toUpperCase();

    if (m1Forward <= 0 || m1Backward <= 0 ||
        m2Forward <= 0 || m2Backward <= 0 ||
        m3Forward <= 0 || m3Backward <= 0)
    {
      bleNotify("ERR:BAD_THRESHOLD");
      return;
    }

    if (mode != "INDEPENDENT" && mode != "RESTRICTED")
    {
      bleNotify("ERR:BAD_FREE_MODE");
      return;
    }

    if (mode == "RESTRICTED" && (xLimit <= 0 || yLimit <= 0 || zLimit <= 0))
    {
      bleNotify("ERR:BAD_FREE_LIMITS");
      return;
    }

    recording = false;
    playing = false;
    resting = false;

    currentSet = 0;
    currentRep = 0;

    freeMode = true;
    freeModeReady = false;
    lastFreeTime = millis();

    Serial.println();
    Serial.println("====================================");
    Serial.println(" FREE MODE START");
    Serial.print(" M1 FWD/BWD: "); Serial.print(m1Forward, 2); Serial.print(" / "); Serial.println(m1Backward, 2);
    Serial.print(" M2 FWD/BWD: "); Serial.print(m2Forward, 2); Serial.print(" / "); Serial.println(m2Backward, 2);
    Serial.print(" M3 FWD/BWD: "); Serial.print(m3Forward, 2); Serial.print(" / "); Serial.println(m3Backward, 2);
    Serial.print(" Mode: "); Serial.println(mode);

    MegaSerial.print("FREE,");
    MegaSerial.print(m1Forward, 3); MegaSerial.print(",");
    MegaSerial.print(m1Backward, 3); MegaSerial.print(",");
    MegaSerial.print(m2Forward, 3); MegaSerial.print(",");
    MegaSerial.print(m2Backward, 3); MegaSerial.print(",");
    MegaSerial.print(m3Forward, 3); MegaSerial.print(",");
    MegaSerial.print(m3Backward, 3); MegaSerial.print(",");
    MegaSerial.print(mode); MegaSerial.print(",");
    MegaSerial.print(xLimit, 2); MegaSerial.print(",");
    MegaSerial.print(yLimit, 2); MegaSerial.print(",");
    MegaSerial.println(zLimit, 2);

    Serial.println("====================================");

    // Wait for FREE_READY from Mega before confirming to phone.
    return;
  }

  if (cmd == "FREE_STOP")
  {
    freeMode = false;
    freeModeReady = false;

    Serial.println();
    Serial.println("====================================");
    Serial.println(" FREE MODE STOP");
    Serial.println("====================================");

    MegaSerial.println("STOP");

    bleNotify("FREE_STOPPED");

    return;
  }

  // ============================================================
  // PLAY IN MOTION / PATH-CONSTRAINED FREE MODE
  // ============================================================

  if (cmd.startsWith("MFREE_SPEED,"))
  {
    MegaSerial.println(cmd);
    return;
  }

  if (cmd.startsWith("MFREE_BEGIN,"))
  {
    String params = cmd.substring(12);
    String tok[7];
    int n = splitCSV(params, tok, 7);

    if (n != 6 && n != 7)
    {
      bleNotify("ERR:BAD_PARAMS");
      return;
    }

    float thresholds[6];
    for (int i = 0; i < 6; ++i) thresholds[i] = tok[i].toFloat();
    float startSpeed = (n == 7) ? tok[6].toFloat() : 2.0f;

    for (int i = 0; i < 6; ++i)
    {
      if (!isfinite(thresholds[i]) || thresholds[i] <= 0.0f || thresholds[i] > 50.0f)
      {
        bleNotify("ERR:BAD_THRESHOLD");
        return;
      }
    }
    if (!isfinite(startSpeed) || startSpeed < 0.5f || startSpeed > 20.0f)
    {
      bleNotify("ERR:SPEED_RANGE");
      return;
    }

    if (freeMode)
    {
      MegaSerial.println("FREE_STOP");
      freeMode = false;
      freeModeReady = false;
    }

    motionFreeModeActive = false;
    motionFreeExpectedPoints = 1;
    motionFreeReceivedPoints = 0;

    String beginCommand = "MFREE_BEGIN";
    for (int i = 0; i < 6; ++i) beginCommand += "," + String(thresholds[i], 3);
    beginCommand += "," + String(startSpeed, 2);
    MegaSerial.println(beginCommand);

    Serial.println("MFREE_BEGIN -> Mega: count-free upload; six thresholds; speed=" + String(startSpeed, 2));
    return;
  }

  if (cmd.startsWith("MFREE_POINT,"))
  {
    if (motionFreeExpectedPoints <= 0)
    {
      bleNotify("ERR:MFREE_NOT_STARTED");
      return;
    }

    if (motionFreeReceivedPoints >= 150)
    {
      bleNotify("ERR:MFREE_TOO_MANY_POINTS");
      return;
    }

    String params = cmd.substring(12);

    String tok[3];
    int n = splitCSV(params, tok, 3);

    if (n != 3)
    {
      bleNotify("ERR:BAD_POINT");
      return;
    }

    float p1 = tok[0].toFloat();
    float p2 = tok[1].toFloat();
    float p3 = tok[2].toFloat();
    if (!isfinite(p1) || !isfinite(p2) || !isfinite(p3))
    {
      bleNotify("ERR:BAD_POINT");
      return;
    }

    MegaSerial.print("MFREE_POINT,");
    MegaSerial.print(p1, 3);
    MegaSerial.print(",");
    MegaSerial.print(p2, 3);
    MegaSerial.print(",");
    MegaSerial.println(p3, 3);

    motionFreeReceivedPoints++;

    Serial.print("MFREE_POINT XYZ ");
    Serial.print(motionFreeReceivedPoints);
    Serial.print(": ");
    Serial.print(p1, 3);
    Serial.print(",");
    Serial.print(p2, 3);
    Serial.print(",");
    Serial.println(p3, 3);

    return;
  }

  if (cmd == "MFREE_END")
  {
    if (motionFreeExpectedPoints <= 0)
    {
      bleNotify("ERR:MFREE_NOT_STARTED");
      return;
    }

    if (motionFreeReceivedPoints < 2)
    {
      bleNotify("ERR:MFREE_NEED_TWO_POINTS");
      return;
    }

    MegaSerial.println("MFREE_END");
    motionFreeExpectedPoints = 0;
    motionFreeModeActive = true;
    Serial.println("MFREE_END -> Mega; points=" + String(motionFreeReceivedPoints));
    return;
  }

  if (cmd == "MFREE_STOP")
  {
    MegaSerial.println("MFREE_STOP");

    motionFreeModeActive = false;
    motionFreeExpectedPoints = 0;
    motionFreeReceivedPoints = 0;

    Serial.println("MFREE_STOP -> Mega");

    return;
  }

  // RECORD_CONFIG,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<speed>
  if(cmd.startsWith("RECORD_CONFIG,"))
  {
    String t[7]; int n=splitCSV(cmd.substring(String("RECORD_CONFIG,").length()),t,7);
    if(n!=7){ bleNotify("ERR:RECORD_CONFIG_FORMAT"); return; }
    float v[6]; for(int i=0;i<6;i++) v[i]=t[i].toFloat();
    float sp=t[6].toFloat();
    if(!validSixThresholds(v) || !isfinite(sp) || sp<GLOBAL_SPEED_MIN || sp>GLOBAL_SPEED_MAX){ bleNotify("ERR:BAD_RECORD_CONFIG"); return; }
    for(int i=0;i<6;i++) recordThresholds[i]=v[i];
    globalSpeedFactor=sp;
    MegaSerial.println(cmd);
    return;
  }

  // SPEED,<factor> can update the common speed while a mode is running.
  if(cmd.startsWith("SPEED,"))
  {
    float sp=cmd.substring(6).toFloat();
    if(!isfinite(sp) || sp<GLOBAL_SPEED_MIN || sp>GLOBAL_SPEED_MAX){ bleNotify("ERR:SPEED_RANGE"); return; }
    globalSpeedFactor=sp;
    MegaSerial.println(cmd);
    return;
  }

  if (cmd == "RECORD")
  {
    startRecording();
    bleNotify("RECORDING_STARTED");
    return;
  }

  if (cmd == "STOP")
  {
    calibrationActive = false;
    bool wasRecording = recording;
    int samples = recordCount;

    strengthTestActive = false;
    elasticModeActive = false;
    trajectoryModeActive = false;
    trajectoryConfigReceived = false;
    trajectoryResting = false;
    trajectoryRestartPending = false;
    if (ankleMomentActive || ankleMomentResting)
      MegaSerial.println("ANKLE_STOP");
    ankleMomentActive = false;
    ankleMomentResting = false;
    stopRecording();

    if (wasRecording && samples > 0)
      bleNotify("RECORD_STOPPED," + String(samples));
    else
      bleNotify("STOPPED");

    return;
  }

  if (cmd == "GETDATA")
  {
    startSendRecordedData();
    return;
  }

  if (cmd == "CLEARRECORD")
  {
    recordCount = 0;
    bleNotify("CLEARED_RECORD");
    return;
  }

  if (cmd.startsWith("UPLOAD_BEGIN,"))
  {
    handleUploadBegin(cmd);
    return;
  }

  if (cmd.startsWith("U,"))
  {
    handleUploadChunk(cmd);
    return;
  }

  if (cmd == "UPLOAD_END")
  {
    handleUploadEnd();
    return;
  }

  if (cmd.startsWith("PLAYUPLOADED:"))
  {
    if(playBuffer==nullptr || playBufferCount==0){ bleNotify("ERR:NO_UPLOADED_MOTION"); return; }
    String p[11]; int n=splitCSV(cmd.substring(13),p,11);
    if(n<1){ bleNotify("ERR:BAD_PARAMS"); return; }
    String mode=p[0]; mode.trim(); mode.toUpperCase();
    bool passive=mode=="PASSIVE", assist=mode=="ASSISTIVE", resist=mode=="RESISTIVE", trig=mode=="TRIGGERED";
    if(!passive && !assist && !resist && !trig){ bleNotify("ERR:BAD_MODE"); return; }

    activeBuffer=playBuffer; activeCount=playBufferCount; pendingMegaModeStr=mode;
    String setsStr="", repsStr="", restStr="";
    if(n==11 && !passive)
    {
      float v[6]; for(int i=0;i<6;i++) v[i]=p[i+1].toFloat();
      float sp=p[7].toFloat();
      if(!validSixThresholds(v) || !isfinite(sp) || sp<GLOBAL_SPEED_MIN || sp>GLOBAL_SPEED_MAX){ bleNotify("ERR:BAD_PLAY_CONFIG"); return; }
      storeModeThresholds(mode,v); globalSpeedFactor=sp;
      setsStr=p[8]; repsStr=p[9]; restStr=p[10];
    }
    else if(n==5 && passive)
    {
      float sp=p[1].toFloat();
      if(!isfinite(sp) || sp<GLOBAL_SPEED_MIN || sp>GLOBAL_SPEED_MAX){ bleNotify("ERR:SPEED_RANGE"); return; }
      globalSpeedFactor=sp; setsStr=p[2]; repsStr=p[3]; restStr=p[4];
    }
    else if(passive)
    {
      setsStr=(n>=2)?p[1]:""; repsStr=(n>=3)?p[2]:""; restStr=(n>=4)?p[3]:"";
    }
    else
    {
      float th=(n>=2)?p[1].toFloat():(assist?1.0f:resist?2.5f:1.5f);
      if(!isfinite(th) || th<=0){ bleNotify("ERR:BAD_THRESHOLD"); return; }
      float v[6]={th,th,th,th,th,th}; storeModeThresholds(mode,v);
      setsStr=(n>=3)?p[2]:""; repsStr=(n>=4)?p[3]:""; restStr=(n>=5)?p[4]:"";
    }
    applySetsRepsRest(setsStr,repsStr,restStr);
    beginPlaybackSession();
    bleNotify("PLAYBACK_STARTED");
    return;
  }

  if (cmd == "CLEAR")
  {
    clearMemory();
    bleNotify("CLEARED");
    return;
  }

  bleNotify("ERR:UNKNOWN_CMD");
}


// ============================================================
// SERIAL COMMANDS (USB debugging)
// ============================================================

void checkUserCommand()
{
    if (!Serial.available()) return;

    String cmd = Serial.readStringUntil('\n');
    cmd.trim();

    if (cmd.length() == 0) return;

    Serial.println();
    Serial.println("====================================");
    Serial.print("SERIAL COMMAND: ");
    Serial.println(cmd);
    Serial.println("====================================");

    handleBleCommand(cmd);
    
}
