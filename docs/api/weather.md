# Weather API: the contract for callers (plans, UI)

What other services may rely on when they call the weather service. If this changes, both
sides change together. Full, always up-to-date docs: `/docs` of the running service.

Base URL: inside Kubernetes and Compose `http://weather:8000` (in plans: setting `WEATHER_URL`);
from the laptop `http://localhost:8005`; later through the gateway `/api/weather`.

## `GET /forecast?lat=<deg>&lon=<deg>&date=<YYYY-MM-DD>`

All three parameters are required. `lat` -90..90, `lon` -180..180 (WGS 84 degrees); `date` is a
day in **Slovenian time**.

### 200: a forecast

```json
{
  "lat": 46.38,
  "lon": 13.84,
  "date": "2026-12-20",
  "available": true,
  "forecast": {
    "weatherCode": 73,
    "tempMinC": -4.2,
    "tempMaxC": -1.6,
    "precipitationMm": 6.9,
    "precipitationProbabilityPct": 100,
    "windMaxKmh": 14.4
  },
  "source": "open-meteo",
  "fetchedAt": "2026-12-15T10:02:00Z"
}
```

| Field | Type | Meaning |
|---|---|---|
| `lat`, `lon` | number | the requested point **rounded to 0.01°** (~1 km); nearby points share one forecast |
| `date` | string | the requested day |
| `available` | boolean | `false` = no forecast for this day (see below) |
| `forecast` | object or `null` | `null` exactly when `available` is `false` |
| `forecast.weatherCode` | int or `null` | WMO code: 0 clear; 1-3 mainly clear to overcast; 45, 48 fog; 51-57 drizzle; 61-67 rain; 71-77 snow; 80-82 showers; 85, 86 snow showers; 95-99 thunderstorm |
| `forecast.tempMinC`, `tempMaxC` | number or `null` | lowest / highest temperature of the day, °C |
| `forecast.precipitationMm` | number or `null` | rain + showers + snow of the day, mm of water |
| `forecast.precipitationProbabilityPct` | int or `null` | highest chance of precipitation during the day, % |
| `forecast.windMaxKmh` | number or `null` | strongest wind of the day, km/h |
| `source` | string | where the forecast comes from (`"open-meteo"`) |
| `fetchedAt` | string or `null` | when the forecast was fetched from the source (ISO 8601, UTC); can be up to `CACHE_TTL_MINUTES` (default 180) old |

Single forecast values can be `null` even when `available` is `true` (Open-Meteo has e.g. no rain
probability for its last forecast day). Show them as "–".

### 200: no forecast for this day

For a day in the past or more than `FORECAST_MAX_DAYS` (default 14) days ahead. **Not an error**:
show "no forecast yet" and carry on.

```json
{"lat": 46.38, "lon": 13.84, "date": "2027-02-01", "available": false,
 "forecast": null, "source": "open-meteo", "fetchedAt": null}
```

### Errors (same shape as every service: `{"code", "message"}`)

| Status | `code` | Meaning | What the caller should do |
|---|---|---|---|
| 422 | `VALIDATION_ERROR` | missing or invalid parameter | a bug in the caller; don't retry |
| 503 | `WEATHER_UNAVAILABLE` | Open-Meteo is down, too slow (> 5 s) or sent nonsense | temporary: show the plan without weather; may retry later |

A caller should also expect the weather service itself to be unreachable (connection error,
timeout) and treat it like `503`: the plan stays usable without weather. Phase 4 adds retry and a
circuit breaker on the caller's side (R13).
