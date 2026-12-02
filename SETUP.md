# Oppsettsguide: Godot, GitHub, Claude Code og Godot MCP

*Sist oppdatert: 2. desember 2026*

Gjør stegene i rekkefølge. Det tar ca. 45–60 minutter totalt. Står du fast, ta et skjermbilde og send det til Claude.

---

## Del 1: Godot 4 på PC-en

1. Gå til **godotengine.org** og trykk **Download**.
2. Velg **Windows** og last ned den vanlige versjonen (**ikke** den som heter ".NET"). Den vanlige versjonen er den som kan lage nettleserspill.
3. Du får en zip-fil. Høyreklikk på den, velg **Pakk ut alle**, og pakk den ut til en ny mappe: `C:\Godot`
4. Åpne mappen. Dobbeltklikk på filen som heter noe som `Godot_v4.x-stable_win64.exe`. (Godot trenger ikke installeres, den kjører rett fra mappen.)
5. Tips: Høyreklikk på filen og velg **Fest til oppgavelinjen**, så finner du den lett.
6. **Eksportmaler** (trengs for å lage .exe og nettleserversjon): Når Godot er åpen, gå til menyen **Editor → Manage Export Templates** og trykk **Download and Install**. Vent til den er ferdig.

> Du trenger ikke lage et prosjekt selv. Claude lager prosjektet med riktige innstillinger (Compatibility-renderer osv.), og du åpner det i Del 3.

---

## Del 2: GitHub (stedet der koden lagres)

GitHub er en "skylagring" for kode. Både telefonen og PC-en jobber mot den samme kopien.

1. Gå til **github.com** og lag en gratis konto (hvis du ikke har en).
2. Trykk **+** øverst til høyre → **New repository**.
3. Fyll inn:
   - **Repository name:** `sverdspill` (eller et annet navn du liker)
   - Velg **Private**
   - Huk av for **Add a README file**
4. Trykk **Create repository**.
5. **Gi Claude tilgang:** Gå til **claude.ai/connect-github** og koble til GitHub-kontoen din. Når den spør om hvilke repositories Claude skal få tilgang til, velg `sverdspill`.
6. **Legg til repoet i dette prosjektet:** Åpne prosjektinnstillingene her i Claude, og legg til `sverdspill` under ressurser (repositories).
7. **Si fra til Claude** når dette er gjort. Da laster Claude opp PLAN.md, ASSETS.md og SETUP.md, og lager selve Godot-prosjektet (Milepæl 0).

---

## Del 3: Claude Code hjemme på PC-en

1. Installer **Git for Windows**: gå til **git-scm.com**, last ned og installer med alle standardvalg (bare trykk "Next" hele veien).
2. Installer **GitHub Desktop**: gå til **desktop.github.com**, installer og logg inn med GitHub-kontoen din.
3. I GitHub Desktop: **File → Clone repository**, velg `sverdspill`, og velg mappen `C:\Spill\sverdspill`. Trykk **Clone**. Nå har du en kopi av prosjektet på PC-en.
4. Installer **Claude-appen for PC** fra **claude.ai/download** og logg inn med samme konto som her.
5. I Claude-appen, gå til **Code**-fanen og velg mappen `C:\Spill\sverdspill`. Nå kan Claude jobbe direkte i prosjektmappen din.
6. Åpne Godot, trykk **Import**, og velg filen `project.godot` i `C:\Spill\sverdspill` (den finnes etter at Claude har laget prosjektet i Milepæl 0).

**Hver gang du kommer hjem:** Åpne GitHub Desktop og trykk **Fetch origin**, og deretter **Pull origin**. Da henter du alt Claude har gjort mens du var på jobb. (Du kan også bare be Claude på PC-en: "Hent nyeste versjon fra GitHub".)

**Når du har lagt inn nye 3D-modeller:** Be Claude på PC-en: "Jeg har lagt inn nye modeller, koble dem inn og lagre på GitHub."

---

## Del 4: Claude Code på telefonen (på jobb)

1. Installer **Claude-appen** på telefonen (App Store / Google Play) og logg inn med samme konto.
2. Gå til dette prosjektet ("Project C - Godot") eller til **Code**-delen i appen.
3. Skriv det du vil ha gjort, f.eks. *"Gjør hugget litt raskere"* eller *"Hvordan går det med Milepæl 1?"*. Claude skriver koden og lagrer den på GitHub.
4. **Test fra telefonen:** Fra Milepæl 0 setter Claude opp en automatisk nettleserversjon av spillet. Du får en fast lenke som alltid viser nyeste versjon. (Musestyrt sverdkamp må testes på en PC, men du kan sjekke at ting lastes og ser riktig ut.)

---

## Del 5: Godot MCP (lar Claude jobbe direkte i Godot hjemme)

Godot MCP er et lite tillegg som lar Claude starte spillet ditt, lese feilmeldinger fra Godot og se hvordan scenene er bygget opp. Det gjør at Claude kan teste og rette feil selv, i stedet for at du må kopiere feilmeldinger.

1. Installer **Node.js**: gå til **nodejs.org**, last ned versjonen merket **LTS** og installer med standardvalg. Start PC-en på nytt etterpå.
2. Åpne Claude-appen på PC-en, **Code**-fanen, i mappen `C:\Spill\sverdspill`.
3. Lim inn denne beskjeden til Claude:
   > Sett opp Godot MCP (Coding-Solo/godot-mcp) for dette prosjektet. Godot ligger i `C:\Godot\` (bruk den nøyaktige filbanen til Godot-programmet der). Test at du kan starte prosjektet og lese feilmeldingene etterpå.
4. Claude kan be deg trykke **Tillat** noen ganger. Det er normalt.
5. Når Claude sier at det fungerer, er du ferdig.

*(For teknisk interesserte: Claude kjører noe tilsvarende `claude mcp add godot -e GODOT_PATH="C:\Godot\Godot_v4.x-stable_win64.exe" -- npx @coding-solo/godot-mcp`. Du trenger ikke gjøre dette selv.)*

---

## Sjekkliste
- [ ] Godot installert i `C:\Godot` + eksportmaler lastet ned
- [ ] GitHub-konto og privat repo `sverdspill`
- [ ] GitHub koblet til Claude, og repoet lagt til i prosjektet
- [ ] Git for Windows + GitHub Desktop installert, repo klonet til `C:\Spill\sverdspill`
- [ ] Claude-appen på PC og telefon
- [ ] Node.js installert, og Godot MCP satt opp av Claude
