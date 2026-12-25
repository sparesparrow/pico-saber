# PICO Saber (pracovní název) — startovní instrukce pro Claude

Stavíme spolu rytmickou VR hru pro **PICO 4 Ultra**: letí kostky, hráč je seká dvěma meči do rytmu.
Rozdíl proti klasickým hrám tohoto žánru: **mapy nejsou předem nakreslené, hra si je skládá sama z hudby, která právě hraje.**

Mluv se mnou česky, krátce, a po každém kroku se zeptej, co dál. Nedělej všechno naráz.

```mermaid
flowchart LR
  classDef audio fill:#ef6c00,color:#fff
  classDef gen fill:#2e7d32,color:#fff
  classDef play fill:#455a64,color:#fff
  song[písnička / mikrofon]:::audio --> bpm[detekce BPM a úderů<br/>za běhu]:::audio
  bpm --> gen[generátor kostek<br/>několik vteřin dopředu]:::gen
  gen --> lane[fronta kostek]:::gen --> vr[VR scéna<br/>meče, zásahy, skóre]:::play
```

## Co hra umí navíc

1. **BPM za běhu**: odhad tempa a úderů z přehrávaného zvuku (spectral flux → onsety → autokorelace pro tempo), průběžně se zpřesňuje.
2. **Generování dopředu**: analýza běží 2–4 s před tím, co hráč slyší, takže kostky můžou vyletět včas a dorazit přesně na úder.
3. **Dynamické mapy**: hustota a směr kostek podle hlasitosti a energie basů, výšek a bicích. Tišší pasáž = méně kostek, refrén = víc.
4. **Návrhářský mód (vlastní choreografie)**: hráč si v brýlích zatančí písničku a hra nahraje, kde a kdy měl ruce. Z toho se uloží mapa: kostky pak létají přesně tam, kam on sahal, srovnané na údery. Varianta: choreografii vytáhnout z tanečního videa rozpoznáním pózy (např. MediaPipe), takže hráč „tančí“ jako tanečník z klipu.

## Postup (jeden krok = jedno sezení)

1. **Rozhovor o hře**: zeptej se mě, co by hra měla mít navíc, jak má vypadat, jak se má jmenovat. Sepiš to do `DESIGN.md`.
2. **Hratelný základ** (už hotový ve složce `pico-saber`): kostky letí v pevném tempu 120 BPM na vygenerovaný beat, meče na ovladačích, zásah nebo minutí, skóre a combo. A/B/X/Y = pauza (pokračovat, znovu, písničky); v menu sekni, nebo namiř a zmáčkni trigger. Kód je v `scripts/main.gd` a `scripts/beat_synth.gd`, test v `tests/smoke.gd`.
3. **BPM a generátor**: nahradit pevné tempo analýzou písničky (soubor `.ogg` nebo `.mp3` v projektu), kostky se generují dopředu.
4. **Ladění**: obtížnost, efekty, výběr písniček.

## Mapy od komunity (priorita)

Hraje mapy ve formátu BeatSaver (v2, v3, v4). Stažený `.zip` stačí nahrát, hra si ho rozbalí a ukáže v seznamu:

```bash
adb push mapa.zip /sdcard/Android/data/com.sparesparrow.picosaber/files/levels/
```

Vyzkoušení bez hráče: hra sama projede nahrané mapy a do logu vypíše řádky `DEMO` (zásahy, fps). Na PC totéž s `-- --demo`.

```bash
adb shell 'am start -n com.sparesparrow.picosaber/com.godot.game.GodotAppLauncher --esa command_line_params "--,--demo,--demo-seconds=30"'
```

Jak dopadla která kostka v poslední hře (vzdálenost meče, předstih, rychlost, úhel) a kolik bylo fps:

```bash
adb shell run-as com.sparesparrow.picosaber cat files/last_run.csv
```

Mapy ani písničky do repozitáře nepatří. Čáry mezi kostkami (oblouky) bere hra z mapy; když je mapa nemá, dopočítá je. Zatím se nehrají články řetězů a změny rychlosti kostek (`njsEvents`).

## Technika (nic nevymýšlej, převezmi)

- Engine: **Godot 4.6.3**, OpenXR, plugin `godot_openxr_vendors` (PICO).
- Šablona: projekt `VRMIDIPiano/godot-app` (github.com/sparesparrow/VRMIDIPiano, větev `pico-godot-app`). Převezmi z něj `export_presets.cfg` (preset „PICO 4 Ultra“), `openxr_action_map.tres` a `addons/godotopenxrvendors`.
- Ovladače: `/interaction_profiles/bytedance/pico4_controller`.
- `addons/` není v gitu (50 MB binárek): rozbal `godotopenxrvendors` v5.2.1 z github.com/GodotVR/godot_openxr_vendors/releases do `addons/`, nebo ho zkopíruj z `VRMIDIPiano/godot-app/addons`.
- Analýza zvuku: Godot `AudioEffectSpectrumAnalyzer` na sběrnici s hudbou. Inspirace pro BPM: `esp32-bpm-detector` (`bpm_detector.h`) na stejném GitHubu.
- Build a instalaci na brýle dělá počítač **studio**: `. ~/vr/env.sh`, potom `godot --headless --path . --export-debug "PICO 4 Ultra" ../pico-saber.apk` a `vr-install ../pico-saber.apk`.
- Kód patří do repozitáře na GitHubu, na větev a PR. Nikdy rovnou do `main`.
