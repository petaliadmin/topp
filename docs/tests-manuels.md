# Tests à faire à la main sur un vrai téléphone

Les tests automatiques simulent le GPS et le réseau. Ceux-ci vérifient ce que seul un vrai téléphone montre : l'économie de batterie de la marque, le vrai GPS et le vrai réseau.

## Avant de commencer

- Un téléphone d'entrée de gamme, de préférence Tecno, Itel, Infinix ou Samsung série A, avec une carte SIM.
- L'APK de la dernière CI : onglet **Actions**, fichier `topp-apk`.
- Un APK compilé avec les réglages du serveur (Supabase et API), et un compte connecté. Sans compte, faites quand même les tests 1 à 4 : le trajet reste dans le téléphone.
- Notez pour chaque test : la marque, le modèle, la version d'Android, le résultat et l'heure.

Ajoutez **Ce téléphone Android** dans Topp, puis démarrez le suivi.

## 1. Autorisations au premier démarrage

| Étape | Attendu |
|---|---|
| Toucher **Démarrer le suivi** (Android 13 ou plus) | Android demande d'autoriser les notifications, puis la position. |
| Accepter les deux | La notification « Topp suit ce téléphone » apparaît et reste affichée. |
| Refaire avec un refus des notifications | Le suivi démarre. **Réglages › Fiabilité du suivi** affiche « Notifications bloquées » et le bouton **Autoriser les notifications** ouvre les réglages Android. |

## 2. Écran éteint (30 minutes)

1. Réglez d'abord la batterie : **Réglages › Fiabilité du suivi › Régler la batterie**, puis suivez le guide de la marque.
2. Démarrez le suivi, éteignez l'écran, mettez le téléphone dans une poche et marchez ou roulez 30 minutes.
3. Rallumez et ouvrez la fiche de ce téléphone.

Attendu : le trajet est continu, sans trou de plus de 2 minutes.

Refaites le test **sans** régler la batterie, pour savoir si la marque coupe le suivi. C'est l'information la plus utile pour la suite.

## 3. Coupure réseau (20 minutes)

1. Suivi démarré, serveur configuré.
2. Activez le mode avion pendant 20 minutes en vous déplaçant. **Gardez la localisation activée** : le GPS marche sans réseau.
3. Désactivez le mode avion.

Attendu : **Réglages** affiche des positions en attente pendant la coupure. Quelques minutes après le retour du réseau, il n'en reste plus aucune et le trajet entier apparaît sur un autre téléphone connecté au même compte, sans doublon.

## 4. Redémarrage

1. Suivi démarré. Redémarrez le téléphone sans ouvrir Topp.
2. Attendez jusqu'à 2 minutes après le déverrouillage.

Attendu : la notification « Topp ne suit plus ce téléphone » apparaît. La toucher ouvre Topp, qui affiche « Suivi repris. » et la notification du suivi revient.

Refaites le test en **arrêtant** le suivi avant de redémarrer : aucune notification ne doit apparaître.

Android interdit de relancer le GPS sans que la personne ouvre l'application. Topp ne peut donc que prévenir. Sur certaines marques (Xiaomi, Tecno…), l'avis n'apparaît que si le démarrage automatique de Topp est autorisé.

## 5. Trajet de 2 heures avec coupures

1. Batterie chargée à plus de 80 %. Notez le pourcentage et l'heure.
2. Démarrez le suivi, écran éteint, pendant un vrai trajet de 2 heures (car rapide, taxi brousse, moto).
3. Pendant le trajet : deux coupures de réseau de 10 minutes (mode avion, localisation activée), et une fois, fermez Topp depuis la liste des applications récentes, puis rouvrez-le.
4. À l'arrivée : notez le pourcentage de batterie, puis ouvrez la fiche de ce téléphone.

Attendu :

- le trajet s'affiche du départ à l'arrivée, sans trou de plus de 2 minutes, sauf entre la fermeture forcée et la réouverture ;
- plus aucune position en attente quelques minutes après le retour du réseau ;
- sur un autre téléphone du même compte, le même trajet, sans doublon.

## 6. Consommation de batterie

Mesurez pendant le test 5 :

| Mesure | Où la lire |
|---|---|
| Batterie perdue en 2 heures | Différence entre le départ et l'arrivée |
| Part de Topp | Paramètres › Batterie › Utilisation par appli |

Repère : on vise moins de 10 % par heure pour Topp seul. Au-delà, on pourra espacer les positions : aujourd'hui, une toutes les 15 s ou tous les 25 m.

## Ce qu'il faut me renvoyer

Pour chaque test : téléphone, version d'Android, résultat (OK ou non), captures d'écran de la fiche et des réglages, et le pourcentage de batterie au début et à la fin.
