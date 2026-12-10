import time
import datetime
import requests
import paho.mqtt.client as mqtt

NOTION_TOKEN = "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"
DATA_SOURCE_ID = "432a68b9-7393-8031-9c19-000bcaecffd8"

HEADERS = {
    "Authorization": f"Bearer {NOTION_TOKEN}",
    "Content-Type": "application/json",
    "Notion-Version": "2026-12-01"
}

history_watts = []
last_push = 0

def log_to_notion(pan, tilt, mode, gain, pred_kwh, advisory):
    payload = {
        "parent": {"data_source_id": DATA_SOURCE_ID},
        "properties": {
            "Timestamp": {"title": [{"text": {"content": datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")}}]},
            "Pan Angle": {"number": pan},
            "Tilt Angle": {"number": tilt},
            "Mode": {"select": {"name": mode}},
            "Efficiency Gain (%)": {"number": round(gain, 1)},
            "Predicted Next-Day kWh": {"number": round(pred_kwh, 2)},
            "Advisory": {"rich_text": [{"text": {"content": advisory}}]}
        }
    }
    response = requests.post("https://api.notion.com/v1/pages", json=payload, headers=HEADERS)
    if response.status_code == 200:
        print(f"[Notion Sync OK] Mode: {mode} | Gain: +{gain:.1f}% | Tomorrow Forecast: {pred_kwh:.2f} kWh")
    else:
        print(f"[Notion Error {response.status_code}]:", response.text)

def on_message(client, userdata, msg):
    global last_push
    try:
        parts = msg.payload.decode().split(",")
        if len(parts) < 4:
            return
        pan, tilt, light, mode = float(parts[0]), float(parts[1]), float(parts[2]), parts[3].strip()

        est_watts = (light / 4095.0) * 300.0
        gain_pct = 32.5 if mode == "Hybrid" else 14.0

        history_watts.append(est_watts)
        if len(history_watts) > 20:
            history_watts.pop(0)

        avg_watts = sum(history_watts) / len(history_watts)
        pred_kwh = (avg_watts * 6.5) / 1000.0

        if mode == "Hybrid" and est_watts > 180:
            advisory = "Peak harvest: Optimal window for clinic cold-chain & water pumping."
        elif mode == "Hybrid":
            advisory = "Moderate sun: Active dual-axis tracking engaged."
        else:
            advisory = "Cloud cover fallback: Servo lock active to conserve battery reserves."

        if time.time() - last_push >= 10:
            log_to_notion(pan, tilt, mode, gain_pct, pred_kwh, advisory)
            last_push = time.time()
    except Exception as e:
        print("Error processing telemetry:", e)

client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
client.on_message = on_message
client.connect("broker.hivemq.com", 1883, 60)
client.subscribe("wokwi/solar/tracker/data")

print("HelioPulse Bridge listening on MQTT... Press Ctrl+C to stop.")
client.loop_forever()