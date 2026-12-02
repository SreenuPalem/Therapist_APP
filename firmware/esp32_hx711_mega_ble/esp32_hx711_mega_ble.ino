#include "HX711.h"
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>


// ============================================================
// ESP32-S3 (N16R8: 16MB flash, 8MB PSRAM)
//
// HX711
// LC1 -> GPIO 13 / 14
// LC2 -> GPIO 9  / 10
// LC3 -> GPIO 11 / 12
//
// UART to Mega
// RX = GPIO 4
// TX = GPIO 5
//
// BLE: Nordic-UART-style service. Phone WRITES commands to RX_CHAR,
// ESP NOTIFIES replies on TX_CHAR.
//
// ------------------------------------------------------------
// STORAGE CHANGE: LittleFS/flash saving has been removed. The
// PHONE (app) is now the source of truth for saved motions. This
// sketch only ever holds ONE recording (recordBuffer, just-captured
// live data) and ONE upload (playBuffer, motion sent by the app to
// be played back) at a time, both in PSRAM.
// ------------------------------------------------------------
//
// BLE COMMAND PROTOCOL (phone -> ESP)
//   PING                              -> OK
//   RECORD                            -> RECORDING_STARTED
//   STOP                              -> RECORD_STOPPED,<n>   (or STOPPED if nothing recorded / was playing)
//   GETDATA                           -> streams "D,<batch of samples>" lines, then "DATA_END,<n>"
//   CLEARRECORD                       -> CLEARED_RECORD        (drop the live recordBuffer)
//   UPLOAD_BEGIN,<count>              -> UPLOAD_READY | ERR:BAD_COUNT | ERR:NOMEM | ERR:BUSY_PLAYING
//   U,<sample>[;<sample>...]          -> (no reply; streamed upload chunks)
//   UPLOAD_END                        -> UPLOAD_OK,<n> | ERR:COUNT_MISMATCH,<got>/<expected>
//   PLAYUPLOADED:<mode>[,<thr>],<sets>,<reps>,<rest>
//                                      -> PLAYBACK_STARTED | ERR:NO_UPLOADED_MOTION | ERR:BAD_MODE | ERR:BAD_PARAMS
//   CLEAR                             -> CLEARED               (wipes recordBuffer AND playBuffer)
//
// Sample encoding (both GETDATA and UPLOAD):  w1,w2,w3,p1,p2,p3
//
// Playback progress notifications (ESP -> phone), unsolicited:
//   REP_DONE,<rep>,<repsPerSet>,<set>,<totalSets>
//   RESTING,<set>,<totalSets>,<restSeconds>
//   SET_STARTED,<set>,<totalSets>
//   ALL_COMPLETE                      (playBuffer is freed automatically right after this)
//
// The ESP <-> Mega UART protocol (RECORD / DATA / STOP / PLAY,<mode>,<thr> /
// TARGET / POS / READY / STOPPED / READY_PLAY / PLAY_DONE) is UNCHANGED -
// the Mega firmware does not need to be touched.
// ============================================================


// ================= HX711 =================

HX711 scale1;
HX711 scale2;
HX711 scale3;

uint8_t dataPin1  = 13, clockPin1 = 14;
uint8_t dataPin2  = 9,  clockPin2 = 10;
uint8_t dataPin3  = 11, clockPin3 = 12;

float calibration_factor1 = 30000.58;
float calibration_factor2 = 24000.0;
float calibration_factor3 = -36600.58;

float weight1 = 0, weight2 = 0, weight3 = 0;


// ================= UART =================

#define RXD2 4
#define TXD2 5

HardwareSerial MegaSerial(1);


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
// LIVE RECORDING BUFFER (PSRAM) - just-captured motion
// ============================================================

const int MAX_SAMPLES_CAP = 10000;   // hard ceiling
int actualMaxSamples = 0;            // real capacity, set at boot
bool usingPsram = false;

RecordData *recordBuffer = nullptr;
int recordCount = 0;


// ================= UPLOADED PLAYBACK BUFFER (PSRAM) =================
// Filled by the phone via UPLOAD_BEGIN / U, / UPLOAD_END, then played
// back with PLAYUPLOADED. Freed automatically once playback finishes.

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


// ---- multi-step SERIAL UI state (USB debugging only, plays recordBuffer) ----

bool waitingForPlayMode     = false;
bool waitingForThreshold    = false;
bool waitingForSetsRepsRest = false;

String pendingMegaModeStr = "";
float  pendingDefaultThreshold = 0;


// ================= ACTIVE PLAYBACK SESSION (mode + sets/reps/rest) =================

String activeMegaModeStr = "";
float  activeThreshold   = -1;

int totalSets  = 1;
int repsPerSet = 1;
int restSeconds = 0;

int currentSet = 0;
int currentRep = 0;

bool resting = false;
unsigned long restStartTime = 0;


// ================= TIMING =================

unsigned long lastRecordTime = 0;
const unsigned long RECORD_INTERVAL = 10;

long motorPosition1 = 0, motorPosition2 = 0, motorPosition3 = 0;

int playIndex = 0;
unsigned long lastPlayTime = 0;
const unsigned long PLAY_INTERVAL = 10;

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
    delay(200);
    server->getAdvertising()->start();
  }
};

class RxCallbacks : public BLECharacteristicCallbacks
{
  void onWrite(BLECharacteristic *characteristic) override
  {
    String value = String(characteristic->getValue().c_str());
    value.trim();
    if (value.length() > 0)
    {
      handleBleCommand(value);
    }
  }
};

void bleNotify(String s)
{
  Serial.println(s);   // mirror to USB serial too, useful for debugging

  if (bleDeviceConnected && bleTxChar != nullptr)
  {
    bleTxChar->setValue(s.c_str());
    bleTxChar->notify();
  }
}

void setupBle()
{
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

  // ---- HX711 ----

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
  Serial.println("Remove all weight.");
  Serial.println("Taring...");
  delay(3000);
  scale1.tare();
  scale2.tare();
  scale3.tare();
  Serial.println("Tare complete.");


  // ---- PSRAM RECORD BUFFER ----

  setupRecordBuffer();


  // ---- BLE ----

  setupBle();


  Serial.println();
  Serial.println("Serial commands (USB debug):");
  Serial.println("record / stop / play / clear");
  Serial.println("====================================");
}


// ============================================================
// PSRAM BUFFER SETUP (for live recording)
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
    size_t usablePsram = (size_t)(ESP.getFreePsram() * 0.5);   // leave room for playBuffer uploads too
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
// MAIN LOOP
// ============================================================

void loop()
{
  readHX711();
  receiveMega();
  checkUserCommand();
  handleRecord();
  handlePlayback();
  handleRest();
}


// ============================================================
// READ HX711
// ============================================================

void readHX711()
{
  if (scale1.is_ready()) weight1 = scale1.get_units(1);
  if (scale2.is_ready()) weight2 = scale2.get_units(1);
  if (scale3.is_ready()) weight3 = scale3.get_units(1);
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
    return;
  }

  if (msg == "PLAY_DONE")
  {
    playing = false;
    Serial.println();
    Serial.println("==== PLAYBACK COMPLETE ====");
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

  Serial.println();
  Serial.println("Sending STOP to Mega...");
  MegaSerial.println("STOP");

  recording = false;
  playing = false;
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
// Batches several samples per BLE notification to cut down on
// the number of packets.
// ============================================================

void sendRecordedData()
{
  const int BATCH = 4;
  String batch = "";
  int inBatch = 0;

  for (int i = 0; i < recordCount; i++)
  {
    if (inBatch > 0) batch += ";";
    batch += String(recordBuffer[i].weight1, 3); batch += ",";
    batch += String(recordBuffer[i].weight2, 3); batch += ",";
    batch += String(recordBuffer[i].weight3, 3); batch += ",";
    batch += String(recordBuffer[i].position1); batch += ",";
    batch += String(recordBuffer[i].position2); batch += ",";
    batch += String(recordBuffer[i].position3);
    inBatch++;

    if (inBatch >= BATCH || i == recordCount - 1)
    {
      bleNotify("D," + batch);
      batch = "";
      inBatch = 0;
      delay(15);   // give the BLE stack/phone time to keep up
    }
  }

  bleNotify("DATA_END," + String(recordCount));
}


// ============================================================
// UPLOAD HANDLING (phone -> ESP, motion to play back)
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
  if (!uploadInProgress || playBuffer == nullptr) return;   // ignore stray chunks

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
// PLAY (just-recorded live buffer) - interactive/Serial path only
// ============================================================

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
  Serial.println("  e.g. passive,3,2,10");
  Serial.println("====================================");

  waitingForPlayMode = true;
}

// splits input on commas into out[], trimmed. returns token count (<= maxTokens)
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

// parses/validates sets,reps,rest strings (blank = default). always succeeds.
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

    if (tokenCount >= 4)   // passive,sets,reps,rest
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

  if (tokenCount >= 5)   // mode,threshold,sets,reps,rest
  {
    activeThreshold = tokens[1].toFloat();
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
  Serial.println("e.g. 3,2,10  ->  3 sets x 2 reps, 10s rest between sets");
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

// starts a fresh playback session: set counters, send first PLAY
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

// (re)sends the PLAY command for the active mode/threshold to the Mega.
void sendPlayCommand()
{
  if (activeMegaModeStr == "PASSIVE")
  {
    MegaSerial.println("PLAY,PASSIVE");
  }
  else
  {
    MegaSerial.print("PLAY,");
    MegaSerial.print(activeMegaModeStr);
    MegaSerial.print(",");
    MegaSerial.println(activeThreshold, 2);
  }
}


// ============================================================
// CLEAR - wipe live buffer + uploaded playback buffer (in memory only)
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
// HANDLE RECORD (live, writes into PSRAM recordBuffer)
// ============================================================

void handleRecord()
{
  if (!recording) return;

  if (millis() - lastRecordTime >= RECORD_INTERVAL)
  {
    lastRecordTime += RECORD_INTERVAL;

    MegaSerial.print("DATA,");
    MegaSerial.print(weight1, 3); MegaSerial.print(",");
    MegaSerial.print(weight2, 3); MegaSerial.print(",");
    MegaSerial.println(weight3, 3);

    if (recordCount < actualMaxSamples)
    {
      recordBuffer[recordCount].weight1 = weight1;
      recordBuffer[recordCount].weight2 = weight2;
      recordBuffer[recordCount].weight3 = weight3;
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
// HANDLE PLAYBACK (plays from activeBuffer, whatever its source)
// ============================================================

void handlePlayback()
{
  if (!playing) return;

  if (playIndex >= activeCount)
  {
    onRepetitionComplete();
    return;
  }

  if (millis() - lastPlayTime >= PLAY_INTERVAL)
  {
    lastPlayTime += PLAY_INTERVAL;

    MegaSerial.print("DATA,");
    MegaSerial.print(weight1, 3); MegaSerial.print(",");
    MegaSerial.print(weight2, 3); MegaSerial.print(",");
    MegaSerial.println(weight3, 3);

    MegaSerial.print("TARGET,");
    MegaSerial.print(activeBuffer[playIndex].position1); MegaSerial.print(",");
    MegaSerial.print(activeBuffer[playIndex].position2); MegaSerial.print(",");
    MegaSerial.println(activeBuffer[playIndex].position3);

    playIndex++;
  }
}


// ============================================================
// SETS / REPS / REST STATE MACHINE
// ============================================================

void onRepetitionComplete()
{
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
    freePlayBuffer();   // the uploaded motion has served its purpose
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
// BLE COMMAND HANDLER
// ============================================================

void handleBleCommand(String cmd)
{
  cmd.trim();

  if (cmd == "PING")
  {
    bleNotify("OK");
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
    bool wasRecording = recording;
    int samples = recordCount;

    stopRecording();

    if (wasRecording && samples > 0)
      bleNotify("RECORD_STOPPED," + String(samples));
    else
      bleNotify("STOPPED");

    return;
  }

  if (cmd == "GETDATA")
  {
    sendRecordedData();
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
    if (playBuffer == nullptr || playBufferCount == 0)
    {
      bleNotify("ERR:NO_UPLOADED_MOTION");
      return;
    }

    String params = cmd.substring(13);

    String ptoks[5];
    int pcount = splitCSV(params, ptoks, 5);

    if (pcount < 1)
    {
      bleNotify("ERR:BAD_PARAMS");
      return;
    }

    String mode = ptoks[0];
    mode.toLowerCase();

    bool isPassive   = (mode == "passive");
    bool isAssistive = (mode == "assistive");
    bool isResistive = (mode == "resistive");
    bool isTriggered = (mode == "triggered");

    if (!isPassive && !isAssistive && !isResistive && !isTriggered)
    {
      bleNotify("ERR:BAD_MODE");
      return;
    }

    activeBuffer = playBuffer;
    activeCount  = playBufferCount;

    String setsStr, repsStr, restStr;

    if (isPassive)
    {
      pendingMegaModeStr = "PASSIVE";
      setsStr = (pcount >= 2) ? ptoks[1] : "";
      repsStr = (pcount >= 3) ? ptoks[2] : "";
      restStr = (pcount >= 4) ? ptoks[3] : "";
    }
    else
    {
      pendingMegaModeStr = isAssistive ? "ASSISTIVE" : (isResistive ? "RESISTIVE" : "TRIGGERED");

      float defaultThresh = isAssistive ? 1.0 : (isResistive ? 2.5 : 1.5);
      activeThreshold = (pcount >= 2) ? ptoks[1].toFloat() : defaultThresh;

      setsStr = (pcount >= 3) ? ptoks[2] : "";
      repsStr = (pcount >= 4) ? ptoks[3] : "";
      restStr = (pcount >= 5) ? ptoks[4] : "";
    }

    applySetsRepsRest(setsStr, repsStr, restStr);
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


  // ---- multi-step prompts take priority ----

  if (waitingForPlayMode)      { handlePlayModeInput(cmd); return; }
  if (waitingForThreshold)     { handleThresholdInput(cmd); return; }
  if (waitingForSetsRepsRest)  { handleSetsRepsRestInput(cmd); return; }


  // ---- normal commands ----

  if (cmd == "record")          startRecording();
  else if (cmd == "stop")       stopRecording();
  else if (cmd == "play")       playLiveRecording();
  else if (cmd == "clear")      clearMemory();
  else Serial.println("Unknown command.");
}
