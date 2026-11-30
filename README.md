# octopus-collector

Collect Octopus Energy Germany ("Intelligent Octopus Go") electricity rates
and smart-charging dispatch windows, and push them to InfluxDB — in the same
point shape as [solectrus/tibber-collector](https://github.com/solectrus/tibber-collector),
so anything that already consumes that measurement (dashboards, Grafana,
a battery-charging decision service like
[senec-charger](https://github.com/solectrus/senec-charger)) can be pointed
at an Octopus DE account instead of Tibber without changing its queries.

## Why this isn't a drop-in 1:1 port

Tibber publishes genuine day-ahead dynamic prices per quarter-hour. Octopus
Germany doesn't: its "Intelligent Octopus Go" tariff has just two fixed daily
timeslots (e.g. `GO` 00:00–05:00 at the cheap rate, `STANDARD` the rest of the
day). There is no real per-quarter-hour price variation to report.

To still produce the same one-point-per-15-minutes shape:

- **`amount`** is the flat rate (in EUR/kWh, gross) that applies to each
  15-minute slot, repeated for every slot in that tariff window, for both
  today and tomorrow (the tariff schedule doesn't change day to day).
- **`level`** is `CHEAP` for the cheapest tariff window, `NORMAL` otherwise —
  and **`VERY_CHEAP`** for any slot that falls inside an Octopus "planned
  dispatch" (a smart-charging window from the API, which can start earlier
  or run longer than the flat `GO` window on a given night). `amount` is
  *not* changed during a dispatch — Octopus doesn't expose a separate price
  for it, dispatches just confirm that the normal cheap-tariff rate applies.

See `app/price_builder.rb` for the exact mapping.

## Running it

```sh
cp .env.example .env
# fill in OCTOPUS_EMAIL, OCTOPUS_PASSWORD, and the INFLUX_* variables —
# point INFLUX_HOST at your existing SOLECTRUS InfluxDB instance.
docker compose up
```

Unlike `tibber-collector`'s compose file, this one does **not** bundle an
InfluxDB container — it assumes you already run one (e.g. as part of your
SOLECTRUS hosting setup) and just need to write into it.

## Environment variables

| Variable                 | Required | Default    | Notes                                                     |
| ------------------------- | -------- | ---------- | ----------------------------------------------------------- |
| `OCTOPUS_EMAIL`           | yes      | –          | Octopus Germany account email                             |
| `OCTOPUS_PASSWORD`        | yes      | –          | Octopus Germany account password                          |
| `OCTOPUS_ACCOUNT_NUMBER`  | no       | auto-discovered | Electricity contract number                           |
| `OCTOPUS_INTERVAL`        | no       | `1800`     | Seconds between fetch/write cycles                         |
| `INFLUX_HOST`             | yes      | –          |                                                             |
| `INFLUX_SCHEMA`           | no       | `http`     |                                                             |
| `INFLUX_PORT`             | no       | `8086`     |                                                             |
| `INFLUX_TOKEN`            | yes      | –          |                                                             |
| `INFLUX_ORG`              | yes      | –          |                                                             |
| `INFLUX_BUCKET`           | yes      | –          |                                                             |
| `INFLUX_MEASUREMENT`      | no       | `Prices`   | Same default as `tibber-collector`                         |

## Data written

One InfluxDB point per 15-minute slot, for today and tomorrow, written every
`OCTOPUS_INTERVAL` seconds (idempotent — same timestamps get overwritten):

- Measurement: `INFLUX_MEASUREMENT` (default `Prices`)
- Fields: `amount` (float, EUR/kWh, gross), `level` (string: `VERY_CHEAP` /
  `CHEAP` / `NORMAL`)
- No tags
- Timestamp: slot start, Unix seconds

## Project layout

Mirrors `tibber-collector`'s layout:

- `app/config.rb` – env parsing
- `app/octopus.rb` – GraphQL client (login/token refresh, account
  auto-discovery, rates, planned dispatches) — ported from
  [`ioBroker.calamari`](https://github.com/iebl/ioBroker.calamari)'s
  `lib/octopusGermany.js`
- `app/price_builder.rb` – maps flat rates + dispatches onto the 15-minute
  grid
- `app/flux_writer.rb` – writes points to InfluxDB
- `app/loop.rb` / `app/main.rb` – scheduling and wiring

## License

MIT
