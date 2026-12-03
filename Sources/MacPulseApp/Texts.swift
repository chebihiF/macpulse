/// Tous les textes affichés, regroupés ici.
enum Texts {
    static let appName = "MacPulse"
    static let freeSpace = "Espace libre"
    static let outOf = "sur"
    static let used = "Utilisé"
    static let loading = "Lecture en cours…"
    static let readFailed = "Impossible de lire l'espace disque."
    static let retry = "Réessayer"
    static let refresh = "Actualiser"
    static let open = "Ouvrir MacPulse"
    static let quit = "Quitter"
    static let comingSoon = "Bientôt disponible"

    static let healthy = "Tout va bien"
    static let warning = "À surveiller"
    static let critical = "Presque plein"

    static let home = "Accueil"
    static let storage = "Stockage"
    static let cleanup = "Nettoyage"
    static let filing = "Rangement"
    static let backup = "Sauvegarde"
    static let journal = "Journal"
    static let settings = "Réglages"

    static let storageHint = "Voir ce qui occupe votre disque."
    static let cleanupHint = "Choisir quoi libérer, élément par élément."
    static let filingHint = "Ranger vos fichiers après un rapport d'impact."
    static let backupHint = "Suivre la protection de vos documents."
    static let journalHint = "Relire chaque action effectuée."
    static let journalEmpty = "Aucune action n'a été faite"
    static let journalEmptyHelp = "Les actions de nettoyage apparaîtront ici."
    static let journalUnreadable = "Le journal est illisible"
    static func journalSkipped(_ count: Int) -> String {
        count == 1 ? "1 ligne illisible ignorée" : "\(count) lignes illisibles ignorées"
    }
    static let journalUnreadableHelp = "Le fichier n'a pas été modifié."

    static func journalAction(_ action: String) -> String {
        switch action {
        case "trash": "Mis à la corbeille"
        case let value where value.hasPrefix("command"): "Nettoyé par l'outil"
        default: action
        }
    }

    static func journalResult(_ result: String) -> String {
        if result == "done" { return "Fait" }
        if result == "intention" { return "Interrompu avant la fin" }
        if let reason = result.split(separator: ": ", maxSplits: 1).dropFirst().first {
            return result.hasPrefix("skipped") ? "Ignoré : \(reason)" : "Échec : \(reason)"
        }
        return result
    }

    static let settingsHint = "Choisir les dossiers autorisés et les alertes."

    static let foldersTitle = "Vos dossiers"
    static let foldersHelp = "MacPulse ne regarde que les dossiers ajoutés ici. La règle la plus stricte l'emporte."
    static let addFolder = "Ajouter un dossier"
    static let addToAnalyze = "À analyser…"
    static let addBuildOnly = "Projets pro (compilations seulement)…"
    static let addExcluded = "À ne jamais ouvrir…"
    static let zonePicker = "Droit"
    static let zoneNormal = "À analyser"
    static let zoneBuildOnly = "Compilations seulement"
    static let zoneExcluded = "Exclu"
    static let removeFolder = "Retirer de la liste"
    static let noFolder = "Aucun dossier choisi"
    static let noFolderHelp = "Ajoutez un dossier à analyser dans Réglages."
    static let goToSettings = "Ouvrir les réglages"
    static let scanBlocked = "Analyse bloquée : le dernier changement de zones n'a pas été enregistré."
    static let configUnreadable = "La liste des dossiers est illisible. L'analyse est bloquée par sécurité."
    static let configNotSaved = "La modification n'a pas pu être enregistrée."

    static let analyze = "Analyser"
    static let analyzing = "Analyse en cours…"
    static let cancel = "Annuler"
    static let unresolvedTitle = "Des règles d'exclusion ne trouvent plus leur dossier"
    static let unresolvedHelp =
        "Renommé, déplacé ou remplacé par un lien, il ne serait plus protégé. Rien n'est analysé sans votre confirmation."
    static let unresolvedConfirm = "Analyser quand même"
    static let analyzeHelp = "Lecture seule : rien n'est modifié."
    static let scanFailed = "L'analyse a échoué."
    static let analyzedTotal = "Espace occupé dans vos dossiers"
    static let byCategory = "Par catégorie"
    static let biggest = "Les plus gros éléments"
    static let showInFinder = "Montrer dans le Finder"
    static let notCounted = "Non compté"
    static let unreadable = "illisibles"
    static let excluded = "exclus"
    static let buildOnly = "en compilations seulement"
    static let cloud = "non téléchargés (iCloud)"

    static let development = "Développement"
    static let applications = "Applications"
    static let documents = "Documents"
    static let media = "Photos, vidéos et sons"
    static let archives = "Archives et installateurs"
    static let other = "Autres"
}

/// Textes de l'écran Nettoyage.
extension Texts {
    static let cleanupFound = "Caches trouvés"
    static let cleanupFoundIn = "dans vos dossiers « à analyser »"
    static let cleanupHelp = "Rien n'est coché ni supprimé sans votre confirmation."
    static let cleanupRunning = "Recherche des caches…"
    static let cleanupFailed = "La recherche a échoué."
    static let cleanupAccessDenied =
        "Certains éléments ne peuvent pas être lus : MacPulse n'y touche pas."
    static let cleanupEmpty = "Aucun cache dans vos dossiers autorisés"
    static let cleanupEmptyHelp =
        "MacPulse ne cherche que dans les dossiers « à analyser ». Choisissez-en un dans Réglages, par exemple votre dossier personnel."
    static let cleanupSearch = "Chercher"
    static let cleanupSearchAgain = "Chercher de nouveau"
    static let cleanupConfigUnreadable = "La liste des dossiers est illisible. La recherche est bloquée par sécurité."

    static let riskSafe = "sûr"
    static let riskCheck = "à vérifier"
    static let blockedPrefix = "Bloqué : "
    static let disabledPrefix = "Désactivé : "
    static let brewDisabledReason = "il agit hors de votre dossier personnel."
    static let locationLabel = "Emplacement"
    static let modifiedLabel = "Modifié"
    static let createdLabel = "Créé"
    static let lastUsedUnknown = "Dernier usage : inconnu"
    static let originLine = "Origine : cache créé par l'outil lui-même."
    static let backTrash = "Retour : depuis la corbeille."
    static let backRecreated = "Retour : l'outil le recrée au besoin."
    static let backPermanent = "Définitif : aucun retour arrière."
    static let skippedTitle = "Caches ignorés"
    static let skippedHelp = "Ces caches ne sont pas proposés, pour la raison indiquée."

    static let nothingChosen = "Aucun élément choisi"
    static let cleanButton = "Nettoyer…"
    static let confirm = "Confirmer"
    static let done = "Terminé"
    static let chosenCount = "éléments choisis"
    static let trashedHeading = "Sera mis à la corbeille"
    static let permanentHeading = "Sera supprimé définitivement"
    static let emptyTrashNote = "L'espace n'est libéré qu'après avoir vidé la corbeille vous-même."
    static let permanentNote = "Effacé pour de bon par l'outil ; recréé par retéléchargement."
    static let cleaning = "Nettoyage en cours…"
    static let resultTitle = "Résultat du nettoyage"
    static let resultDone = "fait"
    static let resultDonePermanent = "supprimé définitivement"
    static let resultDoneTrash = "dans la corbeille"
    static let resultSkipped = "Ignoré : "
    static let resultFailed = "Échec : "

    static func cleanQuestion(count: Int, size: String) -> String {
        "Nettoyer \(count) élément\(count > 1 ? "s" : "") (environ \(size)) ?"
    }
}
