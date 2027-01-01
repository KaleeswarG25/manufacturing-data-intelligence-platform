import json
import os
import random
import time
from datetime import datetime, timezone

from azure.eventhub import EventData, EventHubProducerClient

CONNECTION_STRING = os.environ["EVENTHUB_CONNECTION_STRING"]
EVENTHUB_NAME = os.environ["EVENTHUB_NAME"]

producer = EventHubProducerClient.from_connection_string(
    conn_str=CONNECTION_STRING,
    eventhub_name=EVENTHUB_NAME
)

devices = ["cnc-press-01", "cnc-press-02", "robot-arm-01"]
plants = ["eastus", "westus"]

try:
    while True:
        event = {
            "eventTime": datetime.now(timezone.utc).isoformat(),
            "deviceId": random.choice(devices),
            "plant": random.choice(plants),
            "temperatureC": round(random.uniform(65, 100), 2),
            "vibration": round(random.uniform(0.5, 5.0), 2)
        }

        batch = producer.create_batch()
        batch.add(EventData(json.dumps(event)))

        producer.send_batch(batch)

        print("Sent telemetry:", event)

        time.sleep(2)

finally:
    producer.close()
