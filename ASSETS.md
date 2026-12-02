# Bestillingsliste for 3D-modeller

*Sist oppdatert: 2. desember 2026*

Her er alle 3D-modellene vi trenger, i den rekkefølgen du skal lage dem. **Lag bare modellene for milepælen vi jobber med nå.** Claude sier fra når det er tid for neste.

---

## Slik lager du en modell (samme fremgangsmåte hver gang)

1. **Gemini:** Lim inn prompten fra listen under. Velg det bildet som har tydeligst silhuett og ren bakgrunn.
2. **Meshy AI:** Velg **Image to 3D** og last opp bildet. Bruk innstillingene som står ved modellen.
3. **Last ned** som **.glb**.
4. **Gi filen navnet** som står i listen (små bokstaver, ingen mellomrom), f.eks. `sverd_01.glb`.
5. **Legg filen** i prosjektmappen under `assets/models/`.
6. **Si fra til Claude** at modellen ligger der. Claude kobler den inn og setter teksturgrensen til 1024 × 1024.

### Standard Meshy-innstillinger
Bruk disse hvis ikke noe annet står ved modellen:

| Innstilling | Verdi |
|---|---|
| Modus | Image to 3D |
| Topologi | Triangle |
| Målantall polygoner (Target Polycount) | 10 000 |
| Symmetri | På (for figurer og våpen) |
| Tekstur | På |
| PBR | Av (vi vil ha stilisert, malt utseende) |
| Teksturstørrelse ved eksport | 1024 hvis du får valget (ellers fikser Claude det i Godot) |
| Eksportformat | .glb |

> Meshy endrer menyene sine av og til. Hvis en innstilling har et annet navn, ta et skjermbilde og send det til Claude.

### Felles stil-tillegg til alle Gemini-prompter
Alle promptene under har allerede dette med, men bruk det hvis du lager egne:
> *stylized 3D game asset, hand-painted textures, crisp clean details, bold readable silhouette, not low-poly, not pixel art, plain solid light grey background, no shadows on background, single object centered, full object visible*

---

## Milepæl 1: Musestyrt sverd

### 1. Sverd (`sverd_01.glb`) ⭐ FØRSTE MODELL
- **Rigging:** Ingen. Det er en fast gjenstand.
- **Meshy:** Standard, men **Target Polycount: 3 000** (det er en liten gjenstand).
- **Gemini-prompt:**
```
Concept art of a single one-handed fantasy longsword for a stylized 3D action game. Straight double-edged steel blade with a subtle fuller groove, simple leather-wrapped grip, cross-shaped guard with slightly curved ends, round pommel. Hand-painted stylized textures, crisp clean details, bold readable silhouette, slightly exaggerated proportions. Not low-poly, not pixel art. The sword is shown flat from the side, pointing straight up, perfectly centered, full sword visible, on a plain solid light grey background with no shadows or other objects.
```

### Placeholder (ingen modell trengs)
- Spilleren og treningsdukken lages av Claude med enkle former i Godot.

---

## Milepæl 2: Spillerfigur

### 2. Helten (`helt_01.glb`)
- **Rigging:** Ja, i Meshy (Auto-Rig, tobeint/humanoid).
- **Animasjoner fra Meshy:** Idle, Walk, Run.
- **Meshy:** Standard (10 000 polygoner). Figuren **må stå i T-positur eller A-positur** for at riggingen skal fungere.
- **Ikke** ha sverd i hånden på modellen. Sverdet legges på i Godot.
- **Gemini-prompt:**
```
Full body character concept art of a young sword fighter for a stylized 3D action game. Light leather armor with a few metal plates on the shoulders, short cape, boots, belt with pouches, empty hands with no weapon. Standing in a neutral T-pose facing the camera, arms straight out to the sides, legs slightly apart. Hand-painted stylized textures, crisp clean details, bold readable silhouette, slightly exaggerated proportions. Not low-poly, not pixel art. Full body visible, centered, on a plain solid light grey background with no shadows or other objects.
```

---

## Milepæl 3: Første monster

### 3. Goblin (`goblin_01.glb`)
- **Rigging:** Ja, i Meshy (Auto-Rig, tobeint/humanoid).
- **Animasjoner fra Meshy:** Idle, Run, Attack (slag), Death (hvis tilgjengelig). Claude kan lage enkle angrep med kode hvis Meshy mangler noe.
- **Meshy:** Standard (10 000 polygoner), T-positur.
- **Viktig:** Bar hud på armer og bein, slik at sår og blod synes godt ("tynn hud").
- **Gemini-prompt:**
```
Full body character concept art of a scrawny green goblin warrior for a stylized 3D action game. Bare skinny arms and legs with visible skin, ragged cloth loincloth, small leather shoulder strap, big pointy ears, sharp teeth, no weapon in hands. Standing in a neutral T-pose facing the camera, arms straight out to the sides, legs slightly apart. Hand-painted stylized textures, crisp clean details, bold readable silhouette, exaggerated proportions. Not low-poly, not pixel art. Full body visible, centered, on a plain solid light grey background with no shadows or other objects.
```

### 4. Kutt-merke og blod (ingen Meshy)
- Claude lager disse som enkle bilder/effekter i Godot. Hvis du vil, kan du senere lage et stilisert kutt-bilde i Gemini (vi sier fra).

---

## Milepæl 4: Avkapping

### 5. Løse kroppsdeler for goblin (`goblin_arm.glb`, `goblin_bein.glb`, `goblin_hode.glb`)
- **Rigging:** Ingen.
- **Meshy:** **Target Polycount: 2 000** per del.
- **Fremgangsmåte:** Bruk **samme concept art-bilde som goblinen** i Gemini og be om én kroppsdel om gangen:
```
Using the attached goblin as reference, create concept art of only its severed left arm, from shoulder to fingers, as a separate stylized 3D game asset. Same colors, skin and hand-painted style as the reference. Clean flat cut at the shoulder showing stylized red flesh and a bone in the middle. Shown from the side, centered, full object visible, on a plain solid light grey background with no shadows or other objects.
```
(Bytt ut "left arm, from shoulder to fingers" med "left leg, from hip to toes" eller "head".)

> Alternativ: Hvis dette blir vanskelig i Meshy, kan Claude prøve å klippe delene ut av selve goblin-modellen med kode. Vi tester det sammen.

---

## Milepæl 5: Flere monstre og arena

### 6. Ulv/varg, firbeint (`varg_01.glb`)
- **Rigging:** Ja, i Meshy (firbeint, hvis Meshy tilbyr det; ellers Smart Rig).
- **Animasjoner:** Idle, Run, Attack (bitt).
- **Meshy:** Standard (10 000 polygoner).
- **Gemini-prompt:**
```
Full body concept art of a lean, menacing dire wolf monster for a stylized 3D action game. Shaggy dark grey fur with some bare scarred skin patches, glowing yellow eyes, oversized jaws. Standing on all four legs in a neutral side view, legs straight, tail straight back. Hand-painted stylized textures, crisp clean details, bold readable silhouette, exaggerated proportions. Not low-poly, not pixel art. Full body visible, centered, on a plain solid light grey background with no shadows or other objects.
```

### 7. Kjempe-edderkopp, prosedyral animasjon (`edderkopp_kropp.glb` + `edderkopp_bein.glb`)
- **Rigging:** Nei. Lages som **separate deler**: én kropp og **ett** bein (Claude kopierer beinet 8 ganger og animerer det med kode).
- **Meshy:** Kropp 6 000 polygoner, bein 1 000 polygoner.
- **Gemini-prompt (kropp):**
```
Concept art of the body of a giant cave spider monster for a stylized 3D action game, WITHOUT any legs: only the rounded abdomen and the head with fangs and many glowing eyes, purple and black chitin with bare pale skin between plates. Seen from a three-quarter top view. Hand-painted stylized textures, crisp clean details, bold readable silhouette. Not low-poly, not pixel art. Centered, full object visible, on a plain solid light grey background with no shadows or other objects.
```
- **Gemini-prompt (bein):**
```
Concept art of a single straight leg of a giant cave spider monster for a stylized 3D action game, purple and black chitin segments with a sharp pointed tip, shown straight and horizontal from the side. Hand-painted stylized textures, crisp clean details. Not low-poly, not pixel art. Centered, full object visible, on a plain solid light grey background with no shadows or other objects.
```

### 8. Arena-biter (`arena_gulv.glb`, `arena_mur.glb`, `arena_soyle.glb`, `arena_port.glb`)
- **Rigging:** Ingen.
- **Meshy:** 3 000–6 000 polygoner per bit.
- Claude lager arenaen av gjentatte biter, så det holder med noen få. Prompter kommer når vi er der.

---

## Milepæl 6–7
Ingen nye modeller er nødvendige for co-op. Eventuelt flere heltefigurer i ulike farger (samme rigg) og flere monstertyper. Vi legger dem til her når vi kommer dit.
