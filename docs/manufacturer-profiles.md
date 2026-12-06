# Manufacturer profiles

Standard OBD2 only reaches the emissions modules (engine, transmission,
hybrid). Other modules, such as ABS, airbag or body control, sit at CAN
addresses that each manufacturer chooses. A manufacturer profile tells the
app where those modules are on one family of vehicles.

## Rules

- **Verified data only.** A profile is added only after its addresses have
  been confirmed on a real vehicle (with the tool and vehicle named) or taken
  from manufacturer documentation that we are allowed to use. The `verified`
  field records where. A guessed address is never added: it would show
  nothing, or show another module's data under the wrong name.
- **Read-only, always.** A profile lists addresses and identifiers. It cannot
  add services. The app reads with UDS service 19 (reporting sub-functions
  only) and service 22, whatever a profile contains. A profile with a
  `services` field is rejected.
- **No invented meanings.** A profile does not carry fault descriptions.
  Manufacturer-specific codes stay "unknown" until a verified description
  pack provides them.

## Format (version 1)

```json
{
  "format": 1,
  "id": "example-make-2015-2020",
  "name": "Example make, 2015 to 2020 platforms",
  "wmis": ["ABC"],
  "verified": {
    "source": "Read on a 2017 Example Model with tool X; addresses match workshop manual section Y",
    "date": "2026-12-06"
  },
  "modules": [
    {
      "name": "ABS",
      "bus": "can11",
      "requestId": "760",
      "responseId": "768",
      "dids": { "F1A0": "Module coding (read only)" }
    }
  ]
}
```

- `wmis`: the first three VIN characters the profile applies to.
- `bus`: `can11` (ids up to 7FF) or `can29` (8-digit ids such as 18DA28F1).
- `dids`: optional module-specific identifiers to read, with their names.
  The standard identifiers (F187, F189, F18A, F18C, F190 to F197) are
  always read.

The example above is not a real vehicle's data.

## Adding a profile

1. Put the file in `app/assets/profiles/` and add its name to `index.json`.
2. The app validates every profile on start and leaves out any that fail,
   listing the problem on the Advanced Diagnostics screen.
3. Add a simulator vehicle with the same addresses and a test.

Until a profile exists, a module can still be read from Advanced
Diagnostics by entering its request and response ids, if the user knows
them from service information.
