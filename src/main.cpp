#include <ESP32Servo.h>
#include <WiFi.h>
#include <PubSubClient.h>
#include "time.h"

Servo panServo;
Servo tiltServo;

const int SERVO_PAN_PIN = 18;
const int SERVO_TILT_PIN = 19;

const char* ssid = "Wokwi-GUEST";
const char* password = "";
const char* mqttServer = "broker.hivemq.com";
const int mqttPort = 1883;

WiFiClient espClient;
PubSubClient mqttClient(espClient);

const int CLOUD_THRESHOLD = 500;
const int TOLERANCE = 50;
const int MAX_OFFSET = 35;

int currentPan = 90;
int currentTilt = 45;

// Virtual LDR readings driven by Processing GUI
int simTop = 2500, simBottom = 2500, simLeft = 2500, simRight = 2500;
int simHour = 12;

void mqttCallback(char* topic, byte* payload, unsigned int length) {
  String msg = "";
  for (unsigned int i = 0; i < length; i++) msg += (char)payload[i];

  // Expected format from Processing: top,bottom,left,right,hour
  int c1 = msg.indexOf(',');
  int c2 = msg.indexOf(',', c1 + 1);
  int c3 = msg.indexOf(',', c2 + 1);
  int c4 = msg.indexOf(',', c3 + 1);

  if (c4 > 0) {
    simTop    = msg.substring(0, c1).toInt();
    simBottom = msg.substring(c1 + 1, c2).toInt();
    simLeft   = msg.substring(c2 + 1, c3).toInt();
    simRight  = msg.substring(c3 + 1, c4).toInt();
    simHour   = msg.substring(c4 + 1).toInt();
  }
}

void reconnectMQTT() {
  while (!mqttClient.connected()) {
    String clientId = "HelioPulseESP32-" + String(random(0xffff), HEX);
    if (mqttClient.connect(clientId.c_str())) {
      Serial.println("MQTT Connected!");
      mqttClient.subscribe("wokwi/solar/sim/sun");
    } else {
      delay(500);
    }
  }
}

void setup() {
  Serial.begin(115200);
  panServo.attach(SERVO_PAN_PIN);
  tiltServo.attach(SERVO_TILT_PIN);

  WiFi.begin(ssid, password);
  while (WiFi.status() != WL_CONNECTED) delay(250);
  Serial.println("WiFi Connected!");

  mqttClient.setServer(mqttServer, mqttPort);
  mqttClient.setCallback(mqttCallback);
}

void loop() {
  if (!mqttClient.connected()) reconnectMQTT();
  mqttClient.loop();

  // 1. Time baseline from simulated sun hour
  int basePan = map(constrain(simHour, 6, 18), 6, 18, 0, 180);
  int baseTilt = 45;

  int avgLight = (simTop + simBottom + simLeft + simRight) / 4;
  int targetPan = currentPan;
  int targetTilt = currentTilt;
  String modeStr = "Cloud Fallback";

  // 2. Hybrid Decision Engine
  if (avgLight >= CLOUD_THRESHOLD) {
    modeStr = "Hybrid";
    int diffPan = simLeft - simRight;
    int diffTilt = simTop - simBottom;

  if (abs(diffPan) > TOLERANCE)  targetPan  += (diffPan > 0)  ? 5 : -5;
  if (abs(diffTilt) > TOLERANCE) targetTilt += (diffTilt > 0) ? 5 : -5;

    targetPan  = constrain(targetPan,  basePan - MAX_OFFSET,  basePan + MAX_OFFSET);
    targetTilt = constrain(targetTilt, baseTilt - MAX_OFFSET, baseTilt + MAX_OFFSET);
  } else {
    // Cloud fallback locks to time baseline
    targetPan = basePan;
    targetTilt = baseTilt;
  }

  currentPan  = constrain(targetPan,  0, 180);
  currentTilt = constrain(targetTilt, 0, 180);

  // Move physical servos in Wokwi
  panServo.write(currentPan);
  tiltServo.write(currentTilt);

  // Publish live feedback to Processing & Notion
  String outPayload = String(currentPan) + "," + String(currentTilt) + "," + String(avgLight) + "," + modeStr;
  mqttClient.publish("wokwi/solar/tracker/data", outPayload.c_str());

  delay(200);
}