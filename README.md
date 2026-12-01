# MacPulse

Application macOS pour suivre et libérer l'espace disque, puis ranger ses fichiers. Nom de travail.

## État
- Espace libre dans la barre de menus et à l'accueil.
- Réglages : choix des dossiers à analyser, limités aux compilations, ou exclus.
- Stockage : analyse en lecture seule des dossiers choisis, par catégorie et par élément.

Rien n'est déplacé ni supprimé.

## Principes
- Rien n'est supprimé ni déplacé sans un choix explicite.
- Les données restent sur le Mac : pas de code réseau ni de dépendance externe pour l'instant.
- Les dossiers personnels et les exclusions restent dans une configuration locale, hors du dépôt.
- Les tests utilisent des données factices.

## Développer
Prérequis : macOS 26 ou plus récent et Xcode avec Swift 6.2 ou plus récent.

```bash
swift test
```

```bash
swift run macpulse
```

```bash
./scripts/bundle.sh && open build/MacPulse.app
```

## Organisation
- `Sources/MacPulseCore` : logique, testable sans interface.
- `Sources/MacPulseCLI` : ligne de commande.
- `Sources/MacPulseApp` : interface SwiftUI.
- `scripts` : assemblage de l'application et contrôles.

## Livraison
- Chaque PR passe la CI : secrets, absence de code réseau, format, compilation, tests, paquet.
- Une version se publie depuis l'onglet Actions, workflow `release`, sur `main`.
- L'application publiée n'est pas notarisée : elle est destinée à un usage personnel.
