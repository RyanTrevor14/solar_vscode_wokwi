import mqtt.*;

MQTTClient client;
float sunAngle = 0;        // 0° (East) to 180° (West) over 60 seconds
float panelPan = 90;       // Live feedback from ESP32
float panelTilt = 45;      // Live feedback from ESP32
float avgLight = 3000;
String trackingMode = "Waiting for ESP32...";
boolean cloudCover = false;
boolean autoRun = true;
int lastSend = 0;
int lastFrameMs = 0;

final float DAY_DURATION_SEC = 60.0;
final float DEG_PER_SEC = 180.0 / DAY_DURATION_SEC; // 3 deg/sec

void setup() {
  size(900, 650, P3D);
  textSize(16);
  lastFrameMs = millis();

  client = new MQTTClient(this);
  client.connect("mqtt://broker.hivemq.com", "heliopulse_master_" + int(random(10000)));
  client.subscribe("wokwi/solar/tracker/data");
}

void draw() {
  int nowMs = millis();
  float dt = (nowMs - lastFrameMs) / 1000.0;
  lastFrameMs = nowMs;

  if (autoRun) {
    sunAngle += DEG_PER_SEC * dt;
    if (sunAngle >= 180.0) {
      sunAngle -= 180.0; // Seamless loop back to East
    }
  }

  background(cloudCover ? color(110, 125, 140) : color(135, 206, 235));
  lights();

  translate(width / 2, height / 2 + 100, -200);

  // 1. Ground
  pushMatrix();
  fill(34, 139, 34);
  box(800, 10, 800);
  popMatrix();

  // 2. Sun Trajectory
  float sunRad = radians(sunAngle);
  float sunX = map(sunAngle, 0, 180, -350, 350);
  float sunY = -250 * sin(sunRad) - 50;

  pushMatrix();
  translate(sunX, sunY, 0);
  fill(cloudCover ? color(200, 200, 180) : color(255, 215, 0));
  noStroke();
  sphere(30);
  popMatrix();

  // 3. Solar Panel (Driven by live Wokwi servo feedback)
  pushMatrix();
  fill(80);
  translate(0, -50, 0);
  box(20, 100, 20);

  rotateY(radians(panelPan - 90));
  rotateX(radians(panelTilt - 90));

  fill(25, 25, 112);
  stroke(255);
  strokeWeight(2);
  box(240, 8, 150);
  popMatrix();

  // 4. Send virtual LDRs & simulated time to Wokwi every 200ms
  if (nowMs - lastSend >= 200) {
    sendVirtualLDRs();
    lastSend = nowMs;
  }

  // 5. HUD
  float simTimeFloat = map(sunAngle, 0, 180, 6.0, 18.0);
  int simHour = int(simTimeFloat);
  int simMin = int((simTimeFloat - simHour) * 60) % 60;

  camera();
  fill(0);
  text("HELIOPULSE AUTOMATED 60s DAY SIM", 20, 30);
  text(String.format("Sim Clock: %02d:%02d EAT  |  Sun: %.1f°  |  %s", simHour, simMin, sunAngle, autoRun ? "AUTO (60s)" : "PAUSED"), 20, 60);
  text("Mode: " + trackingMode + "  |  Clouds [C]: " + (cloudCover ? "ON" : "OFF"), 20, 90);
  text("ESP32 Feedback -> Pan: " + nf(panelPan, 0, 1) + "° | Tilt: " + nf(panelTilt, 0, 1) + "°  |  [SPACE] Pause/Resume", 20, 120);
}

void keyPressed() {
  if (key == 'c' || key == 'C') {
    cloudCover = !cloudCover;
  } else if (key == ' ') {
    autoRun = !autoRun;
  }
}

void sendVirtualLDRs() {
  int baseLight = cloudCover ? 300 : 3200;
  float targetTilt = map(sin(radians(sunAngle)), 0, 1, 20, 75);

  float panError = sunAngle - panelPan;
  float tiltError = targetTilt - panelTilt;

  int ldrLeft   = constrain(int(baseLight + panError * 25), 0, 4095);
  int ldrRight  = constrain(int(baseLight - panError * 25), 0, 4095);
  int ldrTop    = constrain(int(baseLight + tiltError * 25), 0, 4095);
  int ldrBottom = constrain(int(baseLight - tiltError * 25), 0, 4095);
  int simHour   = int(map(sunAngle, 0, 180, 6, 18));

  String simPayload = ldrTop + "," + ldrBottom + "," + ldrLeft + "," + ldrRight + "," + simHour;
  client.publish("wokwi/solar/sim/sun", simPayload);
}

void messageReceived(String topic, byte[] payload) {
  String msg = new String(payload);
  String[] parts = split(msg, ',');
  if (parts.length >= 4) {
    panelPan = float(parts[0]);
    panelTilt = float(parts[1]);
    avgLight = float(parts[2]);
    trackingMode = trim(parts[3]);
  }
}
