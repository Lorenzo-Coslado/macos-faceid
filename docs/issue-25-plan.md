# Issue #25 · Déclenchement du scan et écran de Fusion

[Signalement GitHub](https://github.com/Lorenzo-Coslado/macos-faceid/issues/25)

## Comportement attendu

| Situation | Comportement de Mugshot |
| --- | --- |
| L’utilisateur ouvre le capot de son MacBook et sa session est verrouillée | Une tentative automatique démarre dès que l’écran est prêt si le déverrouillage Mugshot est activé. |
| L’utilisateur verrouille depuis le menu Apple ou avec `⌃⌘Q` | La caméra reste éteinte. Une petite pastille **Déverrouiller avec Mugshot** permet de démarrer le scan par un clic. La fermeture puis la réouverture du capot déclenchent encore le scan. |
| L’écran se rallume, capot déjà ouvert, ou le Mac sort de veille en arrière-plan | L’écran de verrouillage reste en attente d’un geste. Le réveil du système ou de l’écran, à lui seul, laisse la caméra éteinte. |
| L’utilisateur active **Lancer la reconnaissance sans cliquer** | Une entrée du pointeur dans la pastille, suivie d’un bref maintien, déclenche une tentative. Le survol est désactivé par défaut. Un mouvement ailleurs ou un pointeur déjà posé sur la pastille au moment du verrouillage laisse la caméra éteinte. |
| La reconnaissance échoue, expire ou est annulée | Le mot de passe reste disponible. Un nouveau clic ou un nouveau survol volontaire peut relancer une tentative. |

Sur un Mac sans encoche, le bouton apparaît dans une capsule sous le haut de l’écran, selon la géométrie Fusion existante. Si l’utilisateur désactive Fusion, la pastille et son option de survol sont indisponibles. L’ouverture du capot et le mot de passe restent utilisables. Le réglage principal de déverrouillage reste volontaire et désactivé par défaut sur une installation neuve.

## Ce que font les autres

- **Apple Face ID** cherche automatiquement un visage quand la personne soulève son iPhone ou touche l’écran pour le réveiller. L’ouverture du capot joue le même rôle de geste de reprise sur un MacBook. [Apple, sécurité biométrique](https://support.apple.com/en-afri/guide/security/sec067eb0c9e/web)
- **Windows 11 avec capteur de présence** peut lancer Windows Hello au retour. Après un verrouillage manuel alors que la personne est encore devant l’écran, Microsoft documente l’attente d’un réveil manuel ou d’un départ suivi d’un retour. Ce modèle motive l’attente d’un nouveau geste chez Mugshot. [Microsoft, Wake on Approach](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/sensors-presence-wake-on-approach#debounce-mechanisms)
- **Glance sur macOS** affiche une pastille d’attente dont le survol peut lancer le premier scan. Son code observe le réveil du système et des écrans et prévoit que l’app puisse manquer une notification de verrouillage lorsque le capot se ferme. Glance a également dû adapter son déclenchement via Espace selon la version de macOS. Pour Mugshot, la première version utilise le clic et le survol local sans capter les frappes de `loginwindow`. [Coordinateur Glance](https://github.com/jonnyoo/glance/blob/main/glance/FaceUnlockCoordinator.swift) · [Observateur Glance](https://github.com/jonnyoo/glance/blob/main/glance/LockMonitor.swift) · [Suivi de la touche Espace](https://github.com/jonnyoo/glance/issues/54)
- **FaceMacOS** annonce un scan automatique à l’ouverture du capot ou au réveil de l’écran. C’est une référence pour le parcours à l’ouverture. Chez Mugshot, la veille de l’écran seul garde le comportement d’attente du tableau. [Documentation FaceMacOS](https://github.com/Wissem-Sahli-Engineer/FaceMacOS#facemacos)

## 1. Valider les signaux sur un MacBook

Avant de brancher la caméra, tracer uniquement l’ordre et le temps monotone des événements sur une session graphique réelle. Observer le verrouillage, la veille et le réveil du système et des écrans, les changements de configuration d’affichage, l’état de session et la transition du capot. Vérifier également qu’une petite fenêtre dans l’espace de verrouillage existant reçoit le clic et les événements de survol sans prendre le focus du champ de mot de passe.

Pour le capot, prototyper l’observation des changements d’`IOPMrootDomain` et relire `AppleClamshellState` sur les événements de reprise. Apple documente aussi une notification quand le réglage de veille du capot change. Il faut donc exiger une transition **fermé → ouvert** ou avoir observé le capot fermé avant la veille et ouvert au réveil. Un premier état « ouvert », un écran externe qui se reconnecte et un réveil sans transition laissent la caméra éteinte. L’état inconnu conserve le parcours sur demande. Vérifier la réouverture en mode écran externe, qui peut arriver sans réveil complet. [Apple, état du capot dans IOKit](https://github.com/apple-oss-distributions/xnu/blob/main/iokit/IOKit/pwr_mgt/IOPM.h) · [Apple, réveil des écrans](https://developer.apple.com/documentation/appkit/nsworkspace/screensdidwakenotification) · [Apple, suivi local du pointeur](https://developer.apple.com/documentation/appkit/nstrackingarea/options-swift.struct/activealways)

**Critère de passage.** Sur le matériel testé, la réouverture doit rester identifiable après une veille courte ou longue et avec un écran externe. Un verrouillage manuel, un réveil écran seul et le branchement d’un moniteur doivent rester distincts. La livraison du survol dépend d’une validation dans l’espace de verrouillage réel. Le clic est le parcours principal.

## 2. Implémenter les déclencheurs

1. **Centraliser la décision dans `LockScreenUnlockCoordinator`.** Le verrouillage ouvre une période d’attente. Seuls une réouverture confirmée ou un geste sur la pastille peuvent demander `verify --lock`. Au réveil, relire la session réelle même si l’app n’a pas reçu la notification de verrouillage. Conserver brièvement une réouverture confirmée le temps que l’écran et la session deviennent prêts. Les notifications reçues dans l’ordre inverse doivent aboutir à la même décision.
2. **Associer chaque demande à sa session de verrouillage.** Dédupliquer les notifications de réveil et de capot, puis limiter à un scan actif. Invalider les demandes en attente et les résultats obsolètes au déverrouillage, à la fermeture du capot, au changement de session ou à la désactivation. Un résultat tardif ne peut ni autoriser un déverrouillage, ni effacer l’état du scan suivant. Conserver les vérifications actuelles de consentement, de session et de destination au moment de remettre le mot de passe à macOS.
3. **Réutiliser Fusion pour l’attente.** Ajouter un mode passif au helper existant. Il affiche la cible, laisse le champ de mot de passe garder le focus et remonte une demande de scan au coordinateur. Le daemon conserve le parcours de scan, succès, échec et annulation. Pour le survol optionnel, partir d’un maintien de **450 ms** à mesurer sur le vrai écran verrouillé. Réinitialiser le délai quand le pointeur ressort, lors d’un changement d’écran et après chaque tentative. Exposer le clic comme action d’accessibilité et vérifier son usage avec VoiceOver.
4. **Raccorder les réglages.** Expliquer l’activation automatique à l’ouverture du capot et le rôle du bouton sous **Écran verrouillé**. Laisser le survol optionnel et expliquer le geste dans le libellé et l’aide en français et en anglais.

Le [coordinateur actuel](../menubar/LockScreenUnlockCoordinator.swift), le [helper Fusion](../helpers/faceid-hud.swift) et le [daemon](../faceid/daemon.py) donnent les trois points d’entrée de ce changement.

## 3. Corriger le moniteur de Fusion et permettre de le choisir

Afficher une vignette cliquable par écran sous **Écran verrouillé** quand plusieurs écrans sont disponibles. Proposer **Automatique** par défaut et indiquer visuellement l’écran utilisé. Conserver le choix d’un écran précis quand il est débranché. Quand l’écran revient et est utilisable, reprendre le choix enregistré.

- **Résoudre le choix sur les écrans actifs.** En mode auto, choisir l’écran intégré via `CGDisplayIsBuiltin`, identifié à partir de `NSScreenNumber`. À défaut, prendre l’écran principal de macOS via l’ordre de `NSScreen.screens`. En mode écran précis, essayer le choix puis appliquer le même repli automatique. Utiliser un UUID d’affichage fourni par Core Graphics et vérifier sa persistance au débranchement et au redémarrage. Deux écrans du même modèle doivent pouvoir être distingués. [Apple, écran intégré](https://developer.apple.com/documentation/coregraphics/cgdisplayisbuiltin(_:)) · [Apple, ordre des écrans](https://developer.apple.com/documentation/appkit/nsscreen/main)
- **Partager la politique entre la pastille et le scan.** `Settings` conserve la préférence. Le coordinateur la passe au helper d’attente. Pour le scan, la transmettre au daemon via l’environnement existant et utiliser le redémarrage sérialisé déjà prévu par les réglages. Le daemon passe la préférence au helper uniquement pour le mode verrouillé. Garder `VERIFY` et `VERIFY_LOCK` compatibles avec les appelants existants. [Réglages](../menubar/Branding.swift) · [Cycle de vie du daemon](../menubar/FaceIDApp.swift) · [Commandes existantes](../faceid/verify_client.py)
- **Gérer les changements de configuration.** Réactualiser la liste et recalculer la position quand un écran se branche, se débranche ou devient principal. La pastille se replace sur le nouvel écran cible. Un changement de moniteur pendant un scan conserve une seule tentative. En mode miroir, utiliser la surface logique exposée par macOS. Si aucun écran n’est disponible, différer le HUD jusqu’à ce qu’une surface soit utilisable. [Apple, changement de configuration des écrans](https://developer.apple.com/documentation/appkit/nsapplication/didchangescreenparametersnotification)

La préférence s’applique à Fusion sur écran verrouillé. Le sélecteur de caméra reste indépendant et Fusion pour `sudo` garde son placement actuel. Le correctif d’affichage peut passer en revue séparément pendant la validation des signaux du capot.

## 4. Vérifier avant livraison

| Niveau | Contrôles |
| --- | --- |
| Tests ciblés | Verrouillage seul sans demande, réouverture pendant une session verrouillée, réveils dupliqués ou reçus dans un ordre différent, résultat ancien ignoré, nouvelle tentative après échec, survol annulé à la sortie, curseur déjà dans la cible, préférence d’écran absente ou indisponible, sélection indépendante du focus, aucun écran actif. |
| Intégration | Appel au moteur avec une caméra simulée, même écran pour la pastille et le scan, réglages persistés, traductions complètes, parcours `sudo` et déverrouillage au mot de passe. Lancer `./verify`, les tests d’autorisation, les tests du moteur et `scripts/check-i18n.sh`. |
| MacBook réel | Verrouiller depuis le menu Apple et `⌃⌘Q`, visage devant la caméra. Vérifier que la caméra reste inactive après 15 secondes. Refaire le parcours par clic, puis par survol activé. Ouvrir le capot après une veille courte et prolongée avec session verrouillée. Observer une tentative par ouverture. Tester aussi le champ de mot de passe, Touch ID lorsqu’il est disponible et le changement rapide d’utilisateur. |
| Affichage réel | Tester écran intégré seul, écran externe principal et focalisé, écran externe choisi, capot fermé, débranchement puis retour de l’écran choisi, mode miroir et Mac sans encoche. Vérifier sur l’OS du signalement si le matériel et la bêta sont disponibles. |
| Paquet signé | Construire hors d’Applications via les scripts du dépôt avec l’identité persistante. Vérifier le paquet et la signature complète, exécuter `python3 tests/test_signing_identity.py`, puis valider la version et les droits caméra, Accessibilité et trousseau du processus installé depuis le paquet vérifié. |

**Validation de préparation.** Les lectures IOKit, les notifications AppKit et les API Core Graphics envisagées passent le contrôle de types avec la cible macOS 14 arm64. La propriété de capot existe sur la machine examinée. L’ordre des notifications, les événements reçus par Fusion sous `loginwindow` et la persistance des UUID restent à vérifier en session graphique.
