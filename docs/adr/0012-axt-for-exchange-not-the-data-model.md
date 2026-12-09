# ADR-0012: AXT for exchange with other apps, not as the data model

## Status

Accepted. Implemented by the tickets [cat-1029](https://github.com/paxel/cat-a-log/issues/213) to [cat-1047](https://github.com/paxel/cat-a-log/issues/231), milestone 2.6.0, from the request [#208](https://github.com/paxel/cat-a-log/issues/208).

## Context

[AXT](https://github.com/paxel/axt) is an open standard, written by the same
people as cat(a)log, for small apps to exchange typed records through files,
the local network or a relay. Its libraries exist for Dart (`axt_protocol`)
and Rust (`axt-protocol`). AXT's own examples name cat(a)log as the app that
sends a Pet and an Appointment.

The question was whether cat(a)log should only exchange records with other
apps through AXT, or move its own data onto AXT.

## Decision

cat(a)log keeps its own append-only log (ADR-0001), its sync (ADR-0002) and
its model, on the phone and on the desk. AXT is the format in which it sends
records to other apps and takes records from them:

- Cats go out as Pets, Appointments (a Vet Run as one Appointment related to
  each Pet), every dated Unit Value as a Measurement, chores as Tasks and
  photos as Documents; the catalog's own Fields as the extension
  `catlog.v1.CatFields`.
- A keeper shares with an app through an **App Share**: a standing choice of
  Cats and kinds of records, whose later files carry updates and withdraw
  what left the share.
- Received records are matched onto Cats and Fields in a preview the keeper
  confirms; their values become entries signed by the receiving device, with
  the source app named as their Author.
- Each Catalog has an AXT key per device, apart from its sync key.

## Considered Options

- **AXT as the data model** (rejected). AXT 0.2.0 holds a record as its latest
  state, written by one sender and that sender's own devices; others can only
  propose changes. cat(a)log's group of two to five people edits the same
  Cats, and every Field keeps its history with a date and an Author, from
  which Moves, timelines and Merge are built. AXT's exchange between the
  devices of one owner never travels in a file, while cat(a)log syncs through
  a shared folder and `.catsync` bundles; the alternative, a relay, is a
  server, which ADR-0002 rules out. Moments (ADR-0009) and Hard Delete with
  Ban (ADR-0006) clash with AXT handing records back to a device from its
  siblings. The desk shares the phone's format, so the change could not have
  been made on one of them alone.
- **Types of cat(a)log's own namespace for everything** (rejected): only apps
  that know cat(a)log could take them. Where AXT lacks a general type or a
  relation kind (a place, parentage, being kept at a place), it is asked of
  AXT instead, and the tickets that need it wait for it.
