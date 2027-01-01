SELECT
    deviceId,
    plant,
    AVG(temperatureC) AS averageTemperature,
    MAX(temperatureC) AS maximumTemperature,
    AVG(vibration) AS averageVibration,
    System.Timestamp() AS windowEnd
INTO
    [telemetry-output]
FROM
    [telemetry-input]
GROUP BY
    deviceId,
    plant,
    TumblingWindow(minute, 1)
HAVING
    MAX(temperatureC) > 85
