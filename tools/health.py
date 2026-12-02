#!/usr/bin/env python3
"""Muzn 2.0 daily health check: every model and source the app uses must still return data for Riyadh.
Prints a table and exits 1 if anything is dead, so the workflow can open an issue."""
import json, sys, time, urllib.parse, urllib.request
from datetime import datetime, timedelta, timezone

LAT, LON = 24.7136, 46.6753
H = {"User-Agent": "Muzn-health/2.0"}
# Keep in step with the apps (Api.kt / ModelsService.swift / Services.swift).
MODELS = ["ecmwf_ifs", "ecmwf_aifs025_single", "gfs_seamless", "icon_seamless", "ukmo_seamless", "jma_seamless", "gem_seamless",
          "meteofrance_seamless", "cma_grapes_global", "ncep_aigfs025", "dwd_aicon_global_native", "ncep_hgefs025_ensemble_mean",
          ]
ENSEMBLES = ["ecmwf_ifs025_ensemble", "ecmwf_aifs025_ensemble", "google_weathernext2_ensemble", "ncep_gefs025", "ncep_aigefs025",
             "icon_seamless_eps", "gem_global_ensemble", "ukmo_global_ensemble_20km"]


def get(url, t=60):
    for i in range(3):
        try:
            r = urllib.request.urlopen(urllib.request.Request(url, headers=H), timeout=t)
            return r.status, r.read()
        except Exception as e:
            code = getattr(e, "code", 0)
            if i == 2:
                return code, str(e).encode()
            time.sleep(5)


def q(base, **kw):
    kw.setdefault("latitude", LAT); kw.setdefault("longitude", LON); kw.setdefault("timezone", "auto")
    return base + "?" + urllib.parse.urlencode(kw)


def nonnull(a):
    return sum(1 for v in (a or []) if v is not None)


results = []


def check(name, ok, note=""):
    results.append((name, bool(ok), note))


# Deterministic models: each must give hourly temperature.
st, b = get(q("https://api.open-meteo.com/v1/forecast", hourly="temperature_2m", forecast_days=2, models=",".join(MODELS)))
if st == 200:
    h = json.loads(b)["hourly"]
    for m in MODELS:
        n = nonnull(h.get(f"temperature_2m_{m}"))
        check(f"model {m}", n >= 24, f"{n} hours")
else:
    check("forecast api (models)", False, b[:200].decode(errors="ignore"))

# Main forecast request as the app sends it (fails as a whole if any variable is wrong).
st, b = get(q("https://api.open-meteo.com/v1/forecast",
              current="temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,weather_code,is_day,wind_speed_10m,wind_gusts_10m,wind_direction_10m,precipitation,uv_index,visibility",
              hourly="temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,is_day,wind_speed_10m,wind_gusts_10m,uv_index,relative_humidity_2m,cape,visibility,shortwave_radiation,direct_normal_irradiance,diffuse_radiation,pressure_msl",
              minutely_15="precipitation",
              daily="weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_gusts_10m_max,uv_index_max,sunrise,sunset",
              forecast_days=10))
check("forecast (app request)", st == 200 and nonnull(json.loads(b).get("hourly", {}).get("temperature_2m")) > 200, f"HTTP {st}")

# Garden (2.0).
st, b = get(q("https://api.open-meteo.com/v1/forecast", hourly="et0_fao_evapotranspiration,soil_moisture_0_to_1cm", forecast_days=1))
if st == 200:
    h = json.loads(b)["hourly"]
    check("garden et0", nonnull(h.get("et0_fao_evapotranspiration")) >= 20)
    check("garden soil moisture", nonnull(h.get("soil_moisture_0_to_1cm")) >= 20)
else:
    check("garden api", False, f"HTTP {st}")

# Grand ensemble: each system must have members.
st, b = get(q("https://ensemble-api.open-meteo.com/v1/ensemble", daily="precipitation_sum,temperature_2m_max", forecast_days=10,
              models=",".join(ENSEMBLES)), t=120)
if st == 200:
    d = json.loads(b)["daily"]
    for m in ENSEMBLES:
        members = [k for k in d if k.startswith("temperature_2m_max") and k.endswith("_" + m) and nonnull(d[k]) > 0]
        check(f"ensemble {m}", len(members) >= 5, f"{len(members)} members")
else:
    check("ensemble api", False, b[:200].decode(errors="ignore"))

# Other sources.
st, b = get(q("https://air-quality-api.open-meteo.com/v1/air-quality", hourly="dust", forecast_days=2))
check("dust (CAMS)", st == 200 and nonnull(json.loads(b)["hourly"].get("dust")) > 20, f"HTTP {st}")
st, b = get(q("https://marine-api.open-meteo.com/v1/marine", latitude=26.5, longitude=50.3, hourly="wave_height", forecast_days=1))
check("marine", st == 200, f"HTTP {st}")
st, b = get("https://api.rainviewer.com/public/weather-maps.json")
check("radar (RainViewer)", st == 200 and b"radar" in b, f"HTTP {st}")
st, b = get("https://www.ncm.gov.sa/ar/cap-alerts")
check("warnings (NCM CAP)", st == 200, f"HTTP {st}")
st, b = get("https://view.eumetsat.int/geoserver/ows?service=WMS&request=GetCapabilities&version=1.3.0", t=90)
check("satellite (EUMETSAT)", st == 200 and b"msg_iodc" in b, f"HTTP {st}")
day = (datetime.now(timezone.utc) - timedelta(days=1)).strftime("%Y-%m-%d")
st, b = get(f"https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/VIIRS_NOAA20_CorrectedReflectance_TrueColor/default/{day}/GoogleMapsCompatible_Level9/6/27/41.jpg")
check("true colour (NASA GIBS)", st == 200 and len(b) > 1000, f"HTTP {st}")
st, b = get("https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH?eventlist=TC&alertlevel=Green;Orange;Red")
check("cyclones (GDACS)", st in (200, 204), f"HTTP {st}")

dead = [r for r in results if not r[1]]
print("| source | ok | note |\n|---|---|---|")
for n, ok, note in results:
    print(f"| {n} | {'✅' if ok else '❌'} | {note} |")
sys.exit(1 if dead else 0)
