# Utviklingsplan: Stilisert 3D sverdkampspill (Godot 4)

*Sist oppdatert: 2. desember 2026*

Denne planen deler spillet inn i milepæler. Hver milepæl ender med noe du kan **spille og teste selv**. Vi bygger alltid singleplayer-kjernen først, og legger til co-op til slutt, men vi skriver koden slik at co-op er lett å legge til senere.

**Status nå:** Milepæl 0 til 4 er bygget og kan spilles. Milepæl 3 og 4 (goblin, sår, blødning og avkapping) venter på at Petter tester og sier hva som må justeres. Neste er Milepæl 5.

**Roller**
- **Claude** skriver all kode, setter opp prosjektet og forteller deg hva du skal gjøre.
- **Petter** tester spillet, lager concept art i Gemini, lager 3D-modeller i Meshy og legger dem inn i prosjektmappen.

---

## Faste tekniske regler (gjelder hele prosjektet)

| Område | Valg | Hvorfor |
|---|---|---|
| Motor | Godot 4 (nyeste stabile 4.x, **standard-versjonen**, ikke ".NET") | .NET-versjonen kan ikke eksportere til nettleser |
| Renderer | **Compatibility** fra dag én | Samme utseende på PC og i nettleser |
| Kodespråk | GDScript | Innebygd i Godot, fungerer overalt |
| Eksport | Windows (.exe) + Web (HTML5) | Begge testes fra Milepæl 0 |
| Web-innstilling | Eksport **uten tråder** (Thread Support av) | Kan legges ut på itch.io / GitHub Pages uten spesielle serverinnstillinger |
| Teksturer | Maks **1024 × 1024**, komprimert | Rask lasting i nettleser |
| 3D-modeller | `.glb` fra Meshy, ca. 10 000 polygoner (mindre for våpen og småting) | Balanse mellom detaljer og ytelse |
| Nettverk (senere) | Godot sin innebygde multiplayer over **WebSockets** | Fungerer likt i nettleser og .exe |

### Viktige tekniske fallgruver vi allerede har planlagt rundt
1. **Sårmerker (Decals):** Compatibility-rendereren støtter ikke Godot sin vanlige `Decal`-node. Vi lager derfor sårene på en annen måte: et lite, flatt "kutt-merke" som legges på overflaten der sverdet traff, eller et sår-kart som males inn i monsterets materiale (shader). Resultatet ser likt ut for spilleren.
2. **Blodpartikler:** Vi bruker partikler som fungerer i Compatibility (CPUParticles3D som reserve hvis GPU-partikler ikke ser riktig ut i nettleser).
3. **Musestyring i nettleser:** Nettleseren krever at spilleren klikker i spillvinduet før musen kan "låses" til spillet. Vi lager en "Klikk for å spille"-skjerm.
4. **Nettleser kan ikke være vert:** I co-op kan ikke en nettleser-spiller starte et spill som andre kobler seg til. Vi løser det med en liten server (samme Godot-prosjekt kjørt uten grafikk) eller ved at en .exe-spiller er vert.

### Mappestruktur i prosjektet
```
res://
  assets/models/      <- .glb-filer fra Meshy (her legger du modellene)
  assets/textures/
  assets/audio/
  scenes/             <- spillbrett, spiller, monstre
  scripts/            <- koden
  ui/                 <- menyer og skjermer
```

---

## Milepæl 0: Grunnmur og oppsett ✅ (bygget)
**Mål:** Et tomt Godot-prosjekt som ligger på GitHub og kan eksporteres til både .exe og nettleser.

- **Claude:** Lager prosjektet med riktige innstillinger (Compatibility, 1K-teksturgrense, mappestruktur), lager en enkel testscene (et gulv og en kube), og setter opp automatisk nettleserbygg på GitHub slik at du kan **teste nyeste versjon fra telefonen** via en lenke.
- **Petter:** Følger SETUP.md (installerer Godot, GitHub, Claude Code, Godot MCP).
- **Ferdig når:** Du kan åpne prosjektet i Godot, trykke "Spill" og se kuben, og samme scene vises i nettleseren.

## Milepæl 1: Musestyrt sverd (kjernen i spillet) ✅ (bygget)
**Mål:** Du kan gå rundt og svinge sverdet med musen mot en treningsdukke.

- **Claude:**
  - Spillerfigur som placeholder (en enkel kapsel-figur), tredjepersonskamera, gå/løp med WASD.
  - Sverdet følger musebevegelsene i sanntid.
  - Rolige bevegelser = sverdet glir mykt mellom stillinger (stances), ingen skade.
  - Raske bevegelser over en terskel = aktivt hugg; sverdets treffsone slås på og skaden skaleres etter hastigheten.
  - Treningsdukke som viser skadetall og treffpunkt (en liten markør der sverdet traff).
  - Innstillinger for musefølsomhet og hugg-terskel som du kan justere mens du tester.
- **Petter:** Lager **sverdet** (første 3D-modell, se nederst i ASSETS.md) og tester hvordan svingene føles.
- **Ferdig når:** Det føles bra å svinge sverdet, og dukken registrerer harde vs. svake hugg.

## Milepæl 2: Ekte spillerfigur og animasjon ✅ (bygget)
**Mål:** Placeholder-kapselen byttes ut med en ekte, animert helt.

- **Claude:** Kobler riggen fra Meshy inn i Godot. Underkroppen bruker gå/løp-animasjoner, mens overkropp og sverdarm styres av musen (AnimationTree med BlendSpace2D + armen som "strekker seg" mot sverdposisjonen). Sverdet festes i hånden.
- **Petter:** Lager heltefiguren i Gemini + Meshy, rigger den og legger på idle- og løpeanimasjon i Meshy.
- **Ferdig når:** Helten løper naturlig mens overkroppen svinger sverdet fritt.

## Milepæl 3: Første monster, sår og blødning ✅ (bygget)
**Mål:** Et monster som angriper deg, og som får synlige sår og blør.

- **Claude:**
  - Helse- og skadesystem, enkel monster-AI (gå mot spiller, angripe, dø).
  - Eksakt treffpunkt og vinkel registreres.
  - Kutt-merke legges nøyaktig der sverdet traff, i samme vinkel som hugget.
  - Blodsprut (partikler) ved treff.
  - Blødning over tid per sår for monstre med "tynn hud". Monstre med "tykk hud" (f.eks. rustning) blør ikke.
  - Spillerens helse, enkel skjerm for "Du døde".
- **Petter:** Lager første monster (tobeint, f.eks. en goblin), rigget med idle, løp, angrep og død i Meshy.
- **Ferdig når:** Du kan sloss mot monsteret og se sår og blødning der du traff.

## Milepæl 4: Avkapping av lemmer ✅ (bygget)
**Mål:** Hardt hugg mot et svekket monster kan kutte av en arm eller et bein.

- **Claude:** Hvert lem får egen treffsone. Når monsteret har lav helse og treffes hardt på et lem, skjules lemmet på monsteret, og en løs kroppsdel faller til bakken med fysikk. Blodsprut fra stumpen. Monsteret reagerer (f.eks. halter uten bein).
- **Petter:** Lager de løse kroppsdelene for goblinen (arm, bein, hode) som egne modeller, eller vi bruker smart rig + kode (se ASSETS.md).
- **Ferdig når:** Det går an å kappe av armer/bein, og delene ligger igjen på bakken.
- **Slik ble det:** Hver arm, hvert bein og hodet tåler en viss mengde skade. Et hardt hugg kapper delen av (svake hugg gjør det aldri). Uten en arm kan goblinen ikke slå med den, uten et bein halter den, uten hode eller begge bein dør den. Stumpen blør. Et knusende siste hugg mot kroppen deler goblinen i seks biter.

## Milepæl 5: Flere monstre og horder
**Mål:** Et lite, spillbart PvE-spill alene: en arena med bølger av ulike monstre.

- **Claude:** Bølgesystem (horder), arena-bane, firbeint monster, og minst ett "rart" monster (f.eks. edderkopp eller tentakelvesen) som animeres med kode (prosedyrale bein/tentakler). Ytelsestest med mange monstre i nettleseren.
- **Petter:** Lager arenaen (biter av bane), firbeint monster og et rart monster.
- **Ferdig når:** Du kan spille 5 bølger alene både i .exe og i nettleser uten hakking.

## Milepæl 6: Co-op (flerspiller)
**Mål:** 2–4 spillere sloss sammen mot hordene, både fra .exe og nettleser.

- **Claude:** Nettverkskode over WebSockets, server-versjon av spillet, lobby (opprett/bli med i spill), synkronisering av spillere, sverd, monstre, sår og avkappede lemmer.
- **Petter:** Tester med venner. Vi velger sammen hvor serveren skal kjøre (f.eks. en billig skytjeneste).
- **Ferdig når:** To personer, én i nettleser og én på .exe, kan spille sammen.

## Milepæl 7: Polering og utgivelse
**Mål:** Klart for å vise frem.

- **Claude:** Hovedmeny, innstillinger, lyd og musikk inn i spillet, lastetid-optimalisering, eksport til itch.io.
- **Petter:** Velger/lager lyd og musikk, ikon og bilder til spillsiden.
- **Ferdig når:** Spillet ligger ute og kan lastes ned eller spilles i nettleser.

---

## Slik jobber vi sammen
- **På jobb (telefon):** Planlegg, diskuter og be Claude skrive kode. Endringene lagres på GitHub. Den automatiske nettleserversjonen lar deg teste rett fra telefonen.
- **Hjemme (PC):** Hent nyeste versjon, test i Godot, lag og legg inn 3D-modeller. Med Godot MCP kan Claude se og jobbe direkte i prosjektet ditt.
- Når en milepæl er ferdig, oppdaterer vi denne planen.
