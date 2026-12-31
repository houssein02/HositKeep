# HositKeep — tweak Instagram de Hosit

Tweak iPhone à injecter dans un Instagram modifié (comme ton RyukGram).

## Fonctions, chaque fonction activable et désactivable

1. **Messages éphémères gardés** : les messages éphémères et supprimés
   restent affichés pour toi, sans disparaître.
2. **Photos et vidéos vue unique gardées** : tu peux les revoir, elles
   ne disparaissent pas après la première ouverture.
3. **Sans alerte capture d'écran** : Instagram n'envoie pas d'alerte
   quand tu fais une capture.

## Réglages

**Appui long sur le bouton profil en bas à droite**, dans Instagram.
Une page s'ouvre avec 3 interrupteurs, un par fonction.
Le changement est immédiat, sans redémarrer Instagram.
L'appui court normal sur le profil ne change pas.

## Avant de commencer, honnête

- Il faut un **IPA Instagram déchiffré** ou ton Instagram modifié
  existant. L'Instagram de l'App Store est chiffré, impossible à
  modifier. Aucun IPA piraté n'est fourni avec ce projet.
- Un Instagram modifié peut faire **bloquer ton compte** par Instagram.
  C'est un risque réel, à toi de décider.
- Le tweak n'a pas pu être testé dans un vrai Instagram avant livraison :
  le premier vrai test se fait chez toi. Si une fonction ne marche pas
  sur ta version, dis-le, elle sera corrigée. Les hooks sont défensifs :
  si Instagram renomme une classe, la fonction s'arrête proprement au
  lieu de faire planter l'application.
- Aucune permission demandée, aucun réseau, aucun timer : pas de
  consommation de batterie supplémentaire au repos.

## Fabrication

Prérequis : Theos (https://theos.dev) et le SDK iOS 16.5 dans
`~/theos/sdks`, ou le workflow GitHub Actions fourni
(`.github/workflows/build.yml`, fabrication sur Mac GitHub, artefact
`HositKeep-dylib`).

```sh
./build.sh sideload   # fabrique HositKeep.dylib à injecter
./build.sh            # fabrique le paquet .deb rootless
python3 tests/verify.py   # vérifications syntaxe et compatibilité
```

## Injection pas à pas

### Avec Feather ou GBox (sur l'iPhone)

1. Ouvre Feather ou GBox.
2. Choisis ton IPA Instagram déchiffré / modifié.
3. Dans les options d'injection, ajoute `HositKeep.dylib`.
4. Signe et installe. L'application remplace ton Instagram modifié.
5. Ouvre Instagram, appui long sur le bouton profil en bas à droite :
   la page HositKeep doit s'ouvrir avec les 3 interrupteurs.

### Avec cyan (sur ordinateur)

```sh
cyan -i Instagram.ipa -o Instagram-HositKeep.ipa -f HositKeep.dylib
```

Puis signe l'IPA obtenu et installe-le.

### Avec Signulous

1. Injecte d'abord le tweak avec Feather, GBox ou cyan comme ci-dessus.
2. Envoie l'IPA modifié à Signulous pour la signature, comme Athan Pro
   et KeyPad.
3. Installe l'IPA signé sur l'iPhone.
4. Ne donne jamais ton mot de passe Apple à un service de signature.

## Test chez toi, scénario par scénario

1. Réglages : appui long profil, les 3 interrupteurs s'affichent,
   activés par défaut. Coupe-en un, ferme, rouvre : il reste coupé.
2. Message éphémère : demande à quelqu'un de t'envoyer un message en
   mode éphémère, sors de la conversation, reviens : le message doit
   toujours être là pour toi.
3. Vue unique : reçois une photo vue unique, ouvre-la, ferme, rouvre :
   tu dois pouvoir la revoir.
4. Capture : fais une capture d'écran dans une conversation éphémère :
   l'autre ne doit pas recevoir d'alerte.
5. Coupe chaque fonction dans les réglages et refais le test :
   Instagram doit se comporter comme l'original.

Si un test échoue, note ta version d'Instagram (Réglages Instagram,
en bas) et ce qui s'est passé exactement : la correction se fera sur
la classe concernée.

## Structure du projet

- `src/Tweak.x` : hooks des 3 fonctions + appui long profil, groupes
  défensifs installés seulement si les classes existent.
- `src/HKPreferences.h/.m` : interrupteurs, cache mémoire, défauts
  activés, aucun accès disque sur le chemin chaud.
- `src/HKSettingsViewController.h/.m` : page de réglages dans Instagram.
- `Makefile`, `control`, `HositKeep.plist` : fabrication Theos,
  filtre `com.burbn.instagram` uniquement.
- `tests/verify.py` : vérifications avant livraison (fichiers,
  compatibilité entre fichiers, syntaxe clang, permissions, réseau).
- `build.sh`, `.github/workflows/build.yml` : fabrication locale ou
  GitHub Actions.

Classes Instagram utilisées, relevées dans les sources publiques
actuelles (SCInsta, testé Instagram 418.2.0) :
`IGDirectRealtimeIrisThreadDelta`, `IGDirectMessageUpdate`,
`IGDirectVisualMessage`, `IGScreenshotObserver` et les services de
détection de capture des messages visuels, `IGTabBarButton`.
