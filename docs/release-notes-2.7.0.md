# Release notes 2.7.0

## Summary

Both stores carry 2.5.0, so this release describes the 2.7.0 section only: shares with apps through AXT files. 2.6.0 was tagged, but never released. The provenance of release files, the security policy, the desk's SQLite and the internal upgrades reach no keeper on the phone and stay out. No page on a store frame changed (the new entries sit on the Sync page and among a cat's actions), so the frames on disk are reused. The 2.5.0 listing edits (the toys line) were never pasted into either console; every listing block below starts from the live text again.

- Play Kit — https://claude.ai/artifact/VMpcJLdRv35nZr3hWcoGEh
- App Store Kit — https://claude.ai/artifact/XKTmUQJP8b18gs6wuULv82

<!-- store-kit
live_play: 2.5.0
live_appstore: 2.5.0
head: 2.7.0
sections: 2.7.0
frames: reused
-->

## Play: release notes

<!-- block id=play_notes_en limit=500 lang=en title="Release notes, en-US" where="Production release" -->
```
Added
• Shares with apps: send cats to other apps as AXT files
• Choose per app what goes along: appointments, values, chores, photos
• Clowders, mother and father, and where a cat lived go along
• Open an AXT file from another app, see what it brings, take it or block the app
• Undo what a file brought, in one tap
• Pair the phone with cat(a)log on a computer, so apps see one sender
```

<!-- block id=play_notes_de limit=500 lang=de title="Versionshinweise, de-DE" where="Production release" -->
```
Neu
• Teilen mit Apps: Katzen als AXT-Dateien an andere Apps senden
• Pro App wählen, was mitgeht: Termine, Messwerte, Aufgaben, Fotos
• Kolonien, Mutter und Vater, und wo eine Katze lebte, gehen mit
• AXT-Datei einer anderen App öffnen, sehen, was sie bringt, übernehmen oder die App blockieren
• Rückgängig machen, was eine Datei brachte, mit einem Tipp
• Telefon mit cat(a)log auf einem Computer koppeln, damit Apps einen Absender sehen
```

## App Store: What's New

<!-- block id=appstore_whatsnew_en limit=4000 lang=en title="What's New, English" where="Version information" -->
```
Shares with apps, a new page under Sync, sends cats to other apps as AXT files, an open format other pet and vet apps can read. Every app you share with keeps its own choice: which cats, and whether appointments, measured values, chores, photos and all other fields go along; private data only when you switch it on. The clowders a cat lived in go along with their responsible person, and so do its mother and father and each of its moves. Send file writes the file and hands it on. On a cat's page, Share with an app ticks the cat into a share, or writes an AXT file for any app.

An AXT file from another app opens in cat(a)log, from a messenger, a mail or Files. Before anything is taken, a preview shows what it brings: each cat in it becomes a new cat or updates one you pick, each value goes to a field you pick or is left out, each clowder becomes a new clowder or updates one you pick. A file from an app that never sent you one asks you to accept the app first; Block this app keeps its files out, and Shares with apps lets it back in. Afterwards Undo takes back everything the file brought, and a cat the app later withdraws leaves your catalog again, unless someone wrote on it in the meantime.

Pair with a computer, at the end of Shares with apps, scans the code cat(a)log shows on a computer. Once the number the phone shows is confirmed there, other apps see the phone and the computer as one sender.
```

<!-- block id=appstore_whatsnew_de limit=4000 lang=de title="Neue Funktionen, Deutsch" where="Version information" -->
```
Teilen mit Apps, eine neue Seite unter Sync, schickt Katzen als AXT-Dateien an andere Apps, ein offenes Format, das andere Tier- und Tierarzt-Apps lesen können. Jede App, mit der du teilst, behält ihre eigene Wahl: welche Katzen, und ob Termine, Messwerte, Aufgaben, Fotos und alle anderen Felder mitgehen; private Daten nur, wenn du es einschaltest. Die Kolonien, in denen eine Katze lebte, gehen mit ihrer verantwortlichen Person mit, ebenso ihre Mutter und ihr Vater und jeder ihrer Umzüge. Datei senden schreibt die Datei und reicht sie weiter. Auf der Seite einer Katze hakt Mit einer App teilen die Katze in eine Freigabe ein oder schreibt eine AXT-Datei für jede App.

Eine AXT-Datei einer anderen App öffnet sich in cat(a)log, aus einem Messenger, einer Mail oder Dateien. Bevor etwas übernommen wird, zeigt eine Vorschau, was sie bringt: jede Katze darin wird eine neue Katze oder aktualisiert eine, die du wählst, jeder Wert geht in ein Feld, das du wählst, oder wird weggelassen, jede Kolonie wird eine neue Kolonie oder aktualisiert eine, die du wählst. Eine Datei von einer App, die dir noch nie eine geschickt hat, fragt erst, ob du die App annimmst; Diese App blockieren hält ihre Dateien fern, und Teilen mit Apps lässt sie wieder herein. Danach nimmt Rückgängig alles zurück, was die Datei brachte, und eine Katze, die die App später zurückzieht, verlässt deinen Katalog wieder, außer jemand hat seitdem etwas eingetragen.

Mit einem Computer koppeln, am Ende von Teilen mit Apps, scannt den Code, den cat(a)log auf einem Computer zeigt. Sobald dort die Zahl bestätigt ist, die das Telefon zeigt, sehen andere Apps Telefon und Computer als einen Absender.
```

## Tester notes

<!-- block id=tester_notes limit=4000 lang=en title="What to test" where="TestFlight test information · Play internal track" -->
```
What to test
• Under Sync open Shares with apps; with no app yet the page says how one comes.
• On a cat's page tap Share with an app, then AXT file for any app, and send the file to yourself.
• Open that file from the messenger or Files on a second phone: check the preview offers a new cat or one of yours, Accept and take, then Undo in the summary.
• Open a file from the same sender again after changing the cat on the first phone; check only the change arrives.
• Block the app from the preview, then unblock it under Shares with apps.
• Send a kitten with its mother, from a clowder with a responsible person, that moved once; check the receiving phone gets the clowder, the person, the mother and both moves.
• On the desk app open Shares with apps and Add a phone; on the phone tap Pair with a computer, scan the code, compare the numbers, then Add the phone on the desk.

Known
• Only apps that read and write AXT files can exchange with cat(a)log; until other apps ship it, try it between two phones or a phone and the desk app.
• The translations outside English and German are machine-made.
```

## Play: listing

The live text, verbatim. Changed only through an accepted edit below.

<!-- block id=play_title limit=30 lang=en title="Title" where="Main store listing" -->
```
cat(a)log
```

<!-- block id=play_short_en limit=80 lang=en title="Short description, en-US" where="Main store listing" -->
```
Shared memory of your animals: where each lives, what happened, who did what.
```

<!-- block id=play_short_de limit=80 lang=de title="Kurzbeschreibung, de-DE" where="Main store listing" -->
```
Gemeinsames Gedächtnis eurer Tiere: wo jedes lebt, was geschah, wer was tat.
```

<!-- block id=play_full_en limit=4000 lang=en title="Full description, en-US" where="Main store listing · b i u br count" -->
```
<b>cat(a)log is the shared memory of a group of people who care for cats — or for any pets.</b> It answers, at any time and for every animal: who is this, where does it live right now, what has happened to it, and who did what, when.

It is built for how animal care actually works. Cats move: from the shelter to a foster home, from the foster home to an adopter, out of a garden and onto the street, back again. Several people keep the record: you, the person who covers your weekends, the neighbour who feeds the colony. Nobody has a server, and nothing must get lost.

<b>THE RECORD</b>
• <b>Every animal has a place.</b> Cats live in clowders — your home, a foster home, an adopter's flat, the barn behind the station. Moving one is a dated event, so the record knows where Miezi was in May and who has her now. An animal without a place is a stray, and the app treats it as one.
• <b>Every fact has a date and a name.</b> Neutered, vaccinated, weighed, moved, renamed: the app stores when it happened and who wrote it down, not just the current value. A cat's page reads like a diary. Nothing is ever overwritten; a mistake is corrected with a new entry, and the correction is visible too.
• <b>Weight and every other number get a graph.</b> Weight is built in, in your units — kilograms or pounds, as your region says — and any number you log, a temperature or a dose, is drawn over time: week, month, year, the change since last time, vet visits marked along the way.
• <b>Several people, one record, no server.</b> Each helper carries the whole catalog on their own device. Phones sync directly and encrypted over Wi-Fi, through a folder you already share (Nextcloud, Syncthing, a USB stick), or as a file through any messenger. If two people changed the same thing at once, both versions are shown and you decide.
• <b>One cat is one cat.</b> Chip numbers and registry numbers (TASSO and others, opened with one tap) identify an animal. Two entries that are the same cat are merged, and both histories survive. A stray seen inside the search area of a missing cat is offered as a possible match.

<b>WHAT THAT MEANS DAY TO DAY</b>
• <b>Fostering a litter:</b> which of the ten identical kittens is already neutered, which one went to the family in the next town, and when. One vet appointment for the whole litter — tick the cats that come along, and afterwards note who was treated.
• <b>Feeding a colony:</b> a new face at the feeding spot gets a photo and a position with one tap; when it turns up two streets away, the map draws its trail. Over months, the record shows who belongs to the colony and who was passing through.
• <b>A cat is missing:</b> photograph the poster you hang up, or one somebody else hung up. The app reads the poster, marks the spot, and draws the 500 m area where the cat probably roams. The next sighting inside that area lands on the right cat.
• <b>Your own pets:</b> switch a catalog to pets and it speaks of pets and households — dog, rabbit, horse, whatever lives with you, each with its own breeds. Chip number, vaccinations, vet visits, medication, weight — and appointments in an agenda your phone's calendar can mirror.

<b>ALSO</b>
• Your own fields — "flea treatment", "favourite food", a body temperature in °C or °F — behave like the built-in ones, history and graph included.
• Photos: crop one kitten out of a group picture, or circle it when they are too tangled to crop.
• A printable page per animal with photo and chip code, for the vet or the adopter.
• Exchange cats with other apps through AXT files, with a preview before anything is taken.
• Runs offline. Android, iOS, Windows, macOS, Linux.
• 38 languages, right-to-left included.
• Free, open source (Apache-2.0 / MIT), no ads, no account, no tracking. Your data stays on your devices, in a format you can read and export.
```

<!-- block id=play_full_de limit=4000 lang=de title="Vollständige Beschreibung, de-DE" where="Main store listing · b i u br count" -->
```
<b>cat(a)log ist das gemeinsame Gedächtnis einer Gruppe von Menschen, die sich um Katzen kümmern — oder um andere Haustiere.</b> Es beantwortet jederzeit und für jedes Tier: Wer ist das, wo lebt es gerade, was ist mit ihm passiert, und wer hat wann was gemacht.

Es ist für die Wirklichkeit der Tierhilfe gebaut. Katzen ziehen um: aus dem Tierheim in die Pflegestelle, von der Pflegestelle zu den Adoptanten, aus dem Garten auf die Straße und wieder zurück. Mehrere Leute führen die Aufzeichnungen: du, wer dich am Wochenende vertritt, die Nachbarin, die die Kolonie füttert. Niemand hat einen Server, und nichts darf verloren gehen.

<b>DIE AUFZEICHNUNG</b>
• <b>Jedes Tier hat einen Ort.</b> Katzen leben in Kolonien — dein Zuhause, eine Pflegestelle, die Wohnung der Adoptanten. Ein Umzug ist ein datiertes Ereignis, darum weiß die Aufzeichnung, wo Miezi im Mai war und wer sie jetzt hat. Ein Tier ohne Ort ist ein Streuner, und die App behandelt es so.
• <b>Jede Tatsache hat Datum und Namen.</b> Kastriert, geimpft, gewogen, umgezogen, umbenannt: die App speichert, wann es passiert ist und wer es eingetragen hat, nicht nur den aktuellen Wert. Nichts wird je überschrieben; ein Fehler wird mit einem neuen Eintrag korrigiert, und auch die Korrektur bleibt sichtbar.
• <b>Gewicht und jede andere Zahl bekommen ein Diagramm.</b> Gewicht ist eingebaut, in deinen Einheiten — Kilogramm oder Pfund — und jede Zahl, die du festhältst, wird über die Zeit gezeichnet: Woche, Monat, Jahr, Änderung seit dem letzten Mal.
• <b>Mehrere Leute, eine Aufzeichnung, kein Server.</b> Jede Helferin trägt den ganzen Katalog auf dem eigenen Gerät. Handys gleichen sich direkt und verschlüsselt über WLAN ab, über einen Ordner, den ihr ohnehin teilt (Nextcloud, Syncthing, USB-Stick), oder als Datei über jeden Messenger. Haben zwei Leute gleichzeitig dasselbe geändert, zeigt die App beide Versionen, und ihr entscheidet.
• <b>Eine Katze ist eine Katze.</b> Chipnummern und Registernummern (TASSO und andere, mit einem Tipp geöffnet) identifizieren ein Tier. Zwei Einträge, die dieselbe Katze sind, werden zusammengeführt, und beide Geschichten bleiben erhalten.

<b>WAS DAS IM ALLTAG HEISST</b>
• <b>Einen Wurf in Pflege:</b> welches der zehn gleich aussehenden Kitten ist schon kastriert, welches ist zur Familie im Nachbarort gezogen, und wann. Ein Tierarzttermin für den ganzen Wurf — die Katzen anhaken, die mitkommen, und hinterher festhalten, wer behandelt wurde.
• <b>Eine Kolonie füttern:</b> ein neues Gesicht am Futterplatz bekommt mit einem Tipp Foto und Position; taucht es zwei Straßen weiter wieder auf, zeichnet die Karte seinen Weg. Über Monate zeigt die Aufzeichnung, wer zur Kolonie gehört und wer nur durchkam.
• <b>Eine Katze wird vermisst:</b> fotografiere den Aushang, den du aufhängst, oder einen, den jemand anders aufgehängt hat. Die App liest den Aushang, merkt sich den Ort und zeichnet das 500-m-Gebiet, in dem die Katze wahrscheinlich unterwegs ist. Die nächste Sichtung in diesem Gebiet landet bei der richtigen Katze.
• <b>Die eigenen Tiere:</b> stelle einen Katalog auf Tiere um, und er spricht von Tieren und Haushalten — Hund, Kaninchen, Pferd, was bei dir lebt. Chipnummer, Impfungen, Tierarztbesuche, Medikamente — und Termine in einer Agenda, die der Kalender des Handys spiegeln kann.

<b>AUSSERDEM</b>
• Eigene Felder — „Flohbehandlung“, „Lieblingsfutter“, eine Temperatur — verhalten sich wie die eingebauten, Geschichte und Verlauf inklusive.
• Fotos: ein Kitten aus dem Gruppenbild ausschneiden oder einkreisen, wenn sie zu verknäult sind.
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
• Austausch mit anderen Apps über AXT-Dateien.
• Funktioniert offline. Android, iOS, Windows, macOS, Linux.
• 38 Sprachen, auch von rechts nach links.
• Kostenlos, quelloffen (Apache-2.0 / MIT), ohne Werbung, ohne Konto, ohne Tracking. Deine Daten bleiben auf deinen Geräten, in einem Format, das du lesen und exportieren kannst.
```

<!-- block id=play_privacy_url limit=255 lang=en title="Privacy policy URL" where="Policy and programs · App content · Privacy policy" -->
```
https://paxel.github.io/cat-a-log/privacy-policy.html
```

## App Store: listing

The live text, verbatim; the German blocks are for the locale to add once, as in the 2.0.7 record.

<!-- block id=appstore_name limit=30 lang=en title="Name" where="App information" -->
```
cat(a)log
```

<!-- block id=appstore_subtitle_en limit=30 lang=en title="Subtitle, English" where="App information" -->
```
Shared memory for animal care
```

<!-- block id=appstore_subtitle_de limit=30 lang=de title="Untertitel, Deutsch" where="App information" -->
```
Gedächtnis für die Tierpflege
```

<!-- block id=appstore_promo_en limit=170 lang=en title="Promotional text, English" where="Changeable without a build" -->
```
Which animal is this, where does it live now, what happened, who did what and when — one record, kept by everyone who cares. Cats first, any pet welcome.
```

<!-- block id=appstore_promo_de limit=170 lang=de title="Werbetext, Deutsch" where="Changeable without a build" -->
```
Welches Tier ist das, wo lebt es jetzt, was ist passiert, wer hat wann was gemacht — eine Aufzeichnung für alle, die sich kümmern. Katzen zuerst, jedes Tier willkommen.
```

<!-- block id=appstore_keywords_en limit=100 lang=en title="Keywords, English" where="Comma separated, no spaces" -->
```
cat,pet,foster,rescue,stray,colony,lost cat,missing,adoption,shelter,vet,microchip,weight,offline
```

<!-- block id=appstore_keywords_de limit=100 lang=de title="Schlüsselwörter, Deutsch" where="Comma separated, no spaces" -->
```
Katze,Haustier,Pflegestelle,Tierschutz,Streuner,Kolonie,vermisst,Adoption,Tierheim,Tierarzt,Chip
```

<!-- block id=appstore_desc_en limit=4000 lang=en title="Description, English" where="Plain text" -->
```
cat(a)log is the shared memory of a group of people who care for cats — or for any pets. It answers, at any time and for every animal: who is this, where does it live right now, what has happened to it, and who did what, when.

It is built for how animal care actually works. Cats move: from the shelter to a foster home, from the foster home to an adopter, out of a garden and onto the street, back again. Several people keep the record: you, the person who covers your weekends, the neighbour who feeds the colony. Nobody has a server, and nothing must get lost.

THE RECORD
• Every animal has a place. Cats live in clowders — your home, a foster home, an adopter's flat, the barn behind the station. Moving one is a dated event, so the record knows where Miezi was in May and who has her now. An animal without a place is a stray, and the app treats it as one.
• Every fact has a date and a name. Neutered, vaccinated, weighed, moved, renamed: the app stores when it happened and who wrote it down, not just the current value. A cat's page reads like a diary. Nothing is ever overwritten; a mistake is corrected with a new entry, and the correction is visible too.
• Weight and every other number get a graph. Weight is built in, in your units — kilograms or pounds, as your region says — and any number you log, a temperature or a dose, is drawn over time: week, month, year, the change since last time, vet visits marked along the way.
• Several people, one record, no server. Each helper carries the whole catalog on their own device. Phones sync directly and encrypted over Wi-Fi, through a folder you already share (Nextcloud, Syncthing, a USB stick), or as a file through any messenger. If two people changed the same thing at once, both versions are shown and you decide.
• One cat is one cat. Chip numbers and registry numbers (TASSO and others, opened with one tap) identify an animal. Two entries that are the same cat are merged, and both histories survive. A stray seen inside the search area of a missing cat is offered as a possible match.

WHAT THAT MEANS DAY TO DAY
• Fostering a litter: which of the ten identical kittens is already neutered, which one went to the family in the next town, and when. One vet appointment for the whole litter — tick the cats that come along, and afterwards note who was treated.
• Feeding a colony: a new face at the feeding spot gets a photo and a position with one tap; when it turns up two streets away, the map draws its trail. Over months, the record shows who belongs to the colony and who was passing through.
• A cat is missing: photograph the poster you hang up, or one somebody else hung up. The app reads the poster, marks the spot, and draws the 500 m area where the cat probably roams. The next sighting inside that area lands on the right cat.
• Your own pets: switch a catalog to pets and it speaks of pets and households — dog, rabbit, horse, whatever lives with you, each with its own breeds. Chip number, vaccinations, vet visits, medication, weight — and appointments in an agenda your phone's calendar can mirror.

ALSO
• Your own fields — "flea treatment", "favourite food", a body temperature in °C or °F — behave like the built-in ones, history and graph included.
• Photos: crop one kitten out of a group picture, or circle it when they are too tangled to crop.
• A printable page per animal with photo and chip code, for the vet or the adopter.
• Exchange cats with other apps through AXT files, with a preview before anything is taken.
• Runs offline.
• 38 languages, right-to-left included.
• Free, open source (Apache-2.0 / MIT), no ads, no account, no tracking. Your data stays on your devices, in a format you can read and export.
```

<!-- block id=appstore_desc_de limit=4000 lang=de title="Beschreibung, Deutsch" where="Plain text" -->
```
cat(a)log ist das gemeinsame Gedächtnis einer Gruppe von Menschen, die sich um Katzen kümmern — oder um andere Haustiere. Es beantwortet jederzeit und für jedes Tier: Wer ist das, wo lebt es gerade, was ist mit ihm passiert, und wer hat wann was gemacht.

Es ist für die Wirklichkeit der Tierhilfe gebaut. Katzen ziehen um: aus dem Tierheim in die Pflegestelle, von der Pflegestelle zu den Adoptanten, aus dem Garten auf die Straße und wieder zurück. Mehrere Leute führen die Aufzeichnungen: du, wer dich am Wochenende vertritt, die Nachbarin, die die Kolonie füttert. Niemand hat einen Server, und nichts darf verloren gehen.

DIE AUFZEICHNUNG
• Jedes Tier hat einen Ort. Katzen leben in Kolonien — dein Zuhause, eine Pflegestelle, die Wohnung der Adoptanten. Ein Umzug ist ein datiertes Ereignis, darum weiß die Aufzeichnung, wo Miezi im Mai war und wer sie jetzt hat. Ein Tier ohne Ort ist ein Streuner, und die App behandelt es so.
• Jede Tatsache hat Datum und Namen. Kastriert, geimpft, gewogen, umgezogen, umbenannt: die App speichert, wann es passiert ist und wer es eingetragen hat, nicht nur den aktuellen Wert. Die Seite einer Katze liest sich wie ein Tagebuch. Nichts wird je überschrieben; ein Fehler wird mit einem neuen Eintrag korrigiert, und auch die Korrektur bleibt sichtbar.
• Gewicht und jede andere Zahl bekommen ein Diagramm. Gewicht ist eingebaut, in deinen Einheiten — Kilogramm oder Pfund — und jede Zahl, die du festhältst, wird über die Zeit gezeichnet: Woche, Monat, Jahr, Änderung seit dem letzten Mal.
• Mehrere Leute, eine Aufzeichnung, kein Server. Jede Helferin trägt den ganzen Katalog auf dem eigenen Gerät. Handys gleichen sich direkt und verschlüsselt über WLAN ab, über einen Ordner, den ihr ohnehin teilt (Nextcloud, Syncthing, USB-Stick), oder als Datei über jeden Messenger. Haben zwei Leute gleichzeitig dasselbe geändert, zeigt die App beide Versionen, und ihr entscheidet.
• Eine Katze ist eine Katze. Chipnummern und Registernummern (TASSO und andere, mit einem Tipp geöffnet) identifizieren ein Tier. Zwei Einträge, die dieselbe Katze sind, werden zusammengeführt, und beide Geschichten bleiben erhalten.

WAS DAS IM ALLTAG HEISST
• Einen Wurf in Pflege: welches der zehn gleich aussehenden Kitten ist schon kastriert, welches ist zur Familie im Nachbarort gezogen, und wann. Ein Tierarzttermin für den ganzen Wurf — die Katzen anhaken, die mitkommen, und hinterher festhalten, wer behandelt wurde.
• Eine Kolonie füttern: ein neues Gesicht am Futterplatz bekommt mit einem Tipp Foto und Position; taucht es zwei Straßen weiter wieder auf, zeichnet die Karte seinen Weg. Über Monate zeigt die Aufzeichnung, wer zur Kolonie gehört und wer nur durchkam.
• Eine Katze wird vermisst: fotografiere den Aushang, den du aufhängst, oder einen, den jemand anders aufgehängt hat. Die App liest den Aushang, merkt sich den Ort und zeichnet das 500-m-Gebiet, in dem die Katze wahrscheinlich unterwegs ist. Die nächste Sichtung in diesem Gebiet landet bei der richtigen Katze.
• Die eigenen Tiere: stelle einen Katalog auf Tiere um, und er spricht von Tieren und Haushalten — Hund, Kaninchen, Pferd, was bei dir lebt. Chipnummer, Impfungen, Tierarztbesuche, Medikamente — und Termine in einer Agenda, die der Kalender des Handys spiegeln kann.

AUSSERDEM
• Eigene Felder — „Flohbehandlung“, „Lieblingsfutter“, eine Temperatur — verhalten sich wie die eingebauten, Geschichte und Verlauf inklusive.
• Fotos: ein Kitten aus dem Gruppenbild ausschneiden oder einkreisen, wenn sie zu verknäult sind.
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
• Katzen mit anderen Apps über AXT-Dateien austauschen, mit Vorschau vor dem Übernehmen.
• Funktioniert offline.
• 38 Sprachen, auch von rechts nach links.
• Kostenlos, quelloffen (Apache-2.0 / MIT), ohne Werbung, ohne Konto, ohne Tracking. Deine Daten bleiben auf deinen Geräten, in einem Format, das du lesen und exportieren kannst.
```

<!-- block id=appstore_privacy_url_en limit=255 lang=en title="Privacy Policy URL, English" where="App Privacy · per localization" -->
```
https://paxel.github.io/cat-a-log/privacy-policy.html
```

<!-- block id=appstore_privacy_url_de limit=255 lang=de title="Datenschutz-URL, Deutsch" where="App Privacy · German localization" -->
```
https://paxel.github.io/cat-a-log/de/reference/privacy-policy.html
```

## Edits

One per changed listing line; the block above stays live until an edit is accepted.

<!-- edit block=play_full_en status=accepted -->
Changelog 2.7.0 Added (shares with apps, [cat-1039]): a capability a reader who does not have the app would want named; one line under ALSO, after the printable page.
```
• A printable page per animal with photo and chip code, for the vet or the adopter.
```
```
• A printable page per animal with photo and chip code, for the vet or the adopter.
• Exchange cats with other apps through AXT files, with a preview before anything is taken.
```

<!-- edit block=play_full_de status=accepted -->
Same edit, German, shortened: the description is 4 characters under Play's limit, so the line is shorter and the diary sentence goes, as the 2.5.0 edit proposed.
```
• <b>Jede Tatsache hat Datum und Namen.</b> … nicht nur den aktuellen Wert. Die Seite einer Katze liest sich wie ein Tagebuch. Nichts wird je überschrieben …
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
```
```
• <b>Jede Tatsache hat Datum und Namen.</b> … nicht nur den aktuellen Wert. Nichts wird je überschrieben …
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
• Austausch mit anderen Apps über AXT-Dateien.
```

<!-- edit block=appstore_desc_en status=accepted -->
Same edit, App Store description.
```
• A printable page per animal with photo and chip code, for the vet or the adopter.
```
```
• A printable page per animal with photo and chip code, for the vet or the adopter.
• Exchange cats with other apps through AXT files, with a preview before anything is taken.
```

<!-- edit block=appstore_desc_de status=accepted -->
Same edit, App Store description, German.
```
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
```
```
• Eine druckbare Seite pro Tier mit Foto und Chipcode, für den Tierarzt oder die Adoptanten.
• Katzen mit anderen Apps über AXT-Dateien austauschen, mit Vorschau vor dem Übernehmen.
```

## Screenshots: Play

Reused from disk: no page on a frame changed in 2.7.0. Generator: `flutter test test/screenshots --run-skipped --concurrency=1`. Phone 1080 × 1920, 10-inch tablet 1440 × 2560, 2 to 8 each; the first three carry the listing. Feature graphic: `assets/icon/store/play-feature-1024x500.png`.

| # | Files | Size | What is on it |
|---|---|---|---|
| 1 | `play/play-01-home.png · tablet/tablet10-01-home.png` | 1080 × 1920 · 1440 × 2560 | Home: clowders with cover pictures, favourite first |
| 2 | `play/play-02-clowder.png · tablet/tablet10-02-clowder.png` | 1080 × 1920 · 1440 × 2560 | A clowder with its cats and what is planned |
| 3 | `play/play-03-cat.png · tablet/tablet10-03-cat.png` | 1080 × 1920 · 1440 × 2560 | A cat: photo, what is coming up, the fields |
| 4 | `play/play-04-card.png · tablet/tablet10-04-card.png` | 1080 × 1920 · 1440 × 2560 | The printable card, with the age beside the birth date |
| 5 | `play/play-05-timeline.png · tablet/tablet10-05-timeline.png` | 1080 × 1920 · 1440 × 2560 | The timeline of one cat |
| 6 | `play/play-06-map.png · tablet/tablet10-06-map.png` | 1080 × 1920 · 1440 × 2560 | The map with homes, strays and a trail |
| 7 | `play/play-07-graph.png · tablet/tablet10-07-graph.png` | 1080 × 1920 · 1440 × 2560 | Weight graph, smoothed, with trend |
| 8 | `play/play-08-agenda.png · tablet/tablet10-08-agenda.png` | 1080 × 1920 · 1440 × 2560 | The agenda: today and coming up, chores with their streaks |
| 9 | `play/play-09-poster.png · tablet/tablet10-09-poster.png` | 1080 × 1920 · 1440 × 2560 | The missing poster |
| 10 | `play/play-10-report.png · tablet/tablet10-10-report.png` | 1080 × 1920 · 1440 × 2560 | The report for the vet |
| 11 | `play/play-11-sync.png · tablet/tablet10-11-sync.png` | 1080 × 1920 · 1440 × 2560 | A shared folder: the note that changes wait |
| 12 | `play/play-12-strays.png · tablet/tablet10-12-strays.png` | 1080 × 1920 · 1440 × 2560 | The strays |

## Screenshots: App Store

Reused, like the Play set. iPhone 6.3″ 1206 × 2622 (the class App Store Connect requires), iPhone 6.9″ 1320 × 2868 (optional), iPad 13″ 2064 × 2752, up to 10 each; the first three show in search.

| # | Files | Size | What is on it |
|---|---|---|---|
| 1 | `appstore/iphone-01-home.png · appstore/iphone63-01-home.png · appstore/ipad-01-home.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | Home: clowders with cover pictures, favourite first |
| 2 | `appstore/iphone-02-clowder.png · appstore/iphone63-02-clowder.png · appstore/ipad-02-clowder.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | A clowder with its cats and what is planned |
| 3 | `appstore/iphone-03-cat.png · appstore/iphone63-03-cat.png · appstore/ipad-03-cat.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | A cat: photo, what is coming up, the fields |
| 4 | `appstore/iphone-04-card.png · appstore/iphone63-04-card.png · appstore/ipad-04-card.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The printable card, with the age beside the birth date |
| 5 | `appstore/iphone-05-timeline.png · appstore/iphone63-05-timeline.png · appstore/ipad-05-timeline.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The timeline of one cat |
| 6 | `appstore/iphone-06-map.png · appstore/iphone63-06-map.png · appstore/ipad-06-map.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The map with homes, strays and a trail |
| 7 | `appstore/iphone-07-graph.png · appstore/iphone63-07-graph.png · appstore/ipad-07-graph.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | Weight graph, smoothed, with trend |
| 8 | `appstore/iphone-08-agenda.png · appstore/iphone63-08-agenda.png · appstore/ipad-08-agenda.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The agenda: today and coming up, chores with their streaks |
| 9 | `appstore/iphone-09-poster.png · appstore/iphone63-09-poster.png · appstore/ipad-09-poster.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The missing poster |
| 10 | `appstore/iphone-10-report.png · appstore/iphone63-10-report.png · appstore/ipad-10-report.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The report for the vet |
| 11 | `appstore/iphone-11-sync.png · appstore/iphone63-11-sync.png · appstore/ipad-11-sync.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | A shared folder: the note that changes wait |
| 12 | `appstore/iphone-12-strays.png · appstore/iphone63-12-strays.png · appstore/ipad-12-strays.png` | 1320 × 2868 · 1206 × 2622 · 2064 × 2752 | The strays |

## Play Console, in order

1. Store listing: the full description, en-US and de-DE, only if the shares-with-apps line is accepted; the screenshots stay.
2. Release, Production, Create new release. Add from library: the 2.7.0 bundle (versionCode 268) the tag pipeline already put on Internal testing.
3. Release notes: en-US and de-DE from above, inside the language tags the console shows.
4. Next, then review. Start rollout to Production ships; Save alone parks a draft.
5. Rollout 100 %.

## App Store Connect, in order

1. My Apps, cat(a)log, create the 2.7.0 version under iOS App with +.
2. Previews and Screenshots: unchanged.
3. What's New from above (the English What's New block, not the tester notes), and the description only if the shares-with-apps line is accepted; Promotional Text, Keywords and Support URL stay.
4. German: if the locale has been added under App Information, Localizations, paste the German blocks.
5. Build: pick 2.7.0 (268) from TestFlight, not 161: that one came from the old TestFlight workflow, past the release gate.
6. App Review notes: "Local-network permission is used for direct device-to-device sync; there is no server. Motion data is read only while a cat toy runs, to end it when the device is picked up. AXT files are opened only when the user opens one from another app."
7. Save, Add for Review, Submit.
