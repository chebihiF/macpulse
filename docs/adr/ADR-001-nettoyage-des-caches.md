# ADR-001 : nettoyage des caches développeur
Date : 2026-12-01 · Statut : accepté

## Contexte
La priorité est de libérer de la place. Supprimer par erreur coûte bien plus cher que ne rien faire.
L'application n'a ni code réseau ni dépendance externe.

## Décision
- Liste blanche fermée de caches ; rien d'autre n'est nettoyable.
- Simulation d'abord ; rien n'est pré-coché, chaque élément est choisi et le récapitulatif confirmé.
- Un cache n'est analysé que dans un dossier choisi « à analyser » ; jamais en zone « exclu » ou « builds seulement ».
- Commande officielle de l'outil quand elle existe (résultat annoncé définitif), sinon la corbeille. Jamais de suppression directe.
- L'intention est journalisée avant l'action ; journal non inscriptible : aucune action.
- Tout est revérifié juste avant d'agir. En cas de doute, l'élément est ignoré.

## Alternatives écartées
- Suppression directe : aucun retour arrière.
- Activation cache par cache hors des zones : deux mécanismes d'autorisation à comprendre.
- Nettoyer `node_modules`, `.venv` et sorties de build maintenant : le risque est lié à chaque projet, reporté.
- Vidage complet du cache uv : l'élagage suffit.

## Conséquences
La corbeille ne libère l'espace qu'une fois vidée : l'interface doit le dire. Les commandes officielles sont à vérifier
(accès réseau, portée) avant d'être activées. La suppression passe par une revue critique.
