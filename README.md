# Hotovo

Natívna iOS aplikácia na osobnú evidenciu príjmov a výdavkov v slovenčine. SwiftUI, lokálne JSON dáta, Apple Vision a WidgetKit. Bez bankových integrácií a servera.

## Funkcie

- Evidencia príjmov a výdavkov, kategórie a obchody.
- Fotografia bločku alebo obrázok z galérie, lokálne rozpoznávanie a kontrola pred uložením.
- EUR, USD a CZK s ručnými kurzami; pôvodné sumy a kurzy zostávajú v záznamoch.
- Mesačný prehľad, kruhové diagramy a týždenná/mesačná/ročná štatistika.
- Zopakovanie záznamu, export a obnova JSON.
- Vrstvená ikona vytvorená v Icon Composer.
- Widget: príjmy a výdavky za aktuálny mesiac. Stredný rozmer obsahuje aj počet operácií.

## Požiadavky

macOS a Xcode 26+ pre dokument Icon Composer, iOS 16+. Rozšírenie widgetu podporuje malú a strednú veľkosť na domovskej obrazovke. Nejde o Live Activity ani widget uzamknutej obrazovky.

## Dve schémy — dôležité pre bezplatný účet

| Schéma | Použitie |
| --- | --- |
| `Hotovo` | Bežná aplikácia na iPhone; bez App Groups, vhodná pre bezplatnú Personal Team. |
| `Hotovo-Widget-Demo` | Aplikácia s widgetom a App Group v simulátore. Cieľ je zámerne obmedzený na `iphonesimulator`. |

**Bezplatná Personal Team nepodporuje App Groups.** Automatický widget s reálnymi údajmi na fyzickom iPhone potrebuje App Group a príslušné oprávnenia Apple Developer Program. Kód nie je obchádzkou tohto obmedzenia. Predvolená schéma aplikácie preto widget neobsahuje, aby sa dala na telefóne ďalej používať.

Otvorte `Hotovo.xcodeproj`. Pre telefón zvoľte schému `Hotovo`, svoj iPhone a vlastnú Team v Signing & Capabilities. Súčasnú aplikáciu neodinštalujte; zachovajte pôvodný Bundle Identifier.

### Ukážka widgetu v simulátore

1. Zvoľte schému `Hotovo-Widget-Demo` a simulátor iPhone, potom Run (⌘R).
2. Vložte príjem a výdavok s dátumom v aktuálnom mesiaci. Widget nezobrazuje mesiac vybraný v histórii.
3. V simulátore prejdite na domovskú obrazovku, podržte prázdnu plochu, otvorte pridanie widgetu a vyhľadajte Hotovo.
4. Zvoľte malý alebo stredný rozmer. Ak sa widget ešte neobjaví, najprv otvorte aplikáciu a skúste znovu galériu widgetov.
5. Upravte/odstráňte záznam alebo zmeňte menu prehľadu. Aplikácia po úspešnom zápise uloží súhrn a požiada WidgetKit o aktualizáciu. Presný čas obnovy riadi iOS; nejde o okamžité live dáta.

Bez súhrnu sa zobrazí „Otvorte Hotovo“, nie vymyslené finančné údaje. Pri prechode do nového mesiaca sa nepoužijú sumy starého mesiaca.

### Fyzický iPhone s Apple Developer Program

Potrebujete vlastné identifikátory a registrovanú App Group. V oboch demo targets (`HotovoWidgetDemo`, `HotovoWidget`) zvoľte rovnakú platenú Team, nastavte vlastné Bundle ID s prefixom aplikácie, rovnakú hodnotu `HOTOVO_APP_GROUP` a aktivujte App Groups. Odstráňte obmedzenie `SUPPORTED_PLATFORMS = iphonesimulator` a nastavte SDK na iOS. Bežný target `Hotovo` zostáva samostatnou možnosťou bez widgetu. Nepokúšajte sa používať cudzie certifikáty alebo Team.

## Architektúra widgetu

`Shared/WidgetSnapshot.swift` je spoločný dátový formát a App Group úložisko. `Hotovo/WidgetBridge.swift` vytvára mesačné súčty a počty z potvrdených záznamov s rovnakými konverznými pravidlami ako prehľad. `HotovoWidget/HotovoWidget.swift` používa TimelineProvider a SwiftUI.

Widgetu sa odovzdáva iba mena, mesačné súčty, počty a čas aktualizácie. Nečíta zoznam tovarov, fotografie, poznámky ani názvy obchodov. Pôvodný dátový súbor aplikácie sa nepresúva do App Group a pri aktualizácii zostáva na svojom mieste.

## Testy a overenie

Product → Test (⌘U), schéma `Hotovo` v simulátore. Testy zahŕňajú financie, kurzy, import, úložisko, štatistiky a čisté výpočty widgetu. UI testy používajú oddelené dočasné dáta. Reálne zdieľanie App Group a systémovú galériu widgetov overte manuálne podľa postupu vyššie.

Zdroj bol pripravený v Linux prostredí: kontrola Swift syntaxe, referencií Xcode, schém a plistov nie je iOS zostavenie. Xcode, XCTest, WidgetKit timeline a podpisovanie sa musia overiť na Macu. Nie sú deklarované ako úspešne spustené len na základe statickej kontroly.

## Súkromie a GitHub

Do repozitára patria iba zdroje, ikona a dokumentácia. Osobné JSON zálohy, certifikáty, privátne kľúče, profily a Xcode používateľské dáta sa nezverejňujú. Ukážkové sumy v testoch sú syntetické. Údaje z telefónu nie sú súčasťou tohto projektu.

Licencia zatiaľ nebola zvolená; repozitár sám osebe neudeľuje licenciu na ďalšie používanie kódu alebo grafiky. Pred zverejnením odporúčame skontrolovať obsah a viditeľnosť repozitára.
