/// Liste blanche fermée des caches nettoyables (ADR-001).
///
/// Les emplacements sont ceux par défaut de chaque outil : un emplacement déplacé par un réglage
/// ou une variable d'environnement n'est pas suivi.
public enum CleanupCatalog {
    public static let rules: [CleanupRule] = [
        CleanupRule(
            id: "uv",
            name: "Cache de uv (Python)",
            relativePaths: [".cache/uv"],
            action: .command("uv-cache-prune"),
            risk: .green,
            consequence: "Les éléments inutilisés sont effacés pour de bon. "
                + "uv les téléchargera de nouveau si besoin.",
            reversibility: .permanent,
            blockingProcesses: ["uv"]
        ),
        CleanupRule(
            id: "pip",
            name: "Cache de pip (Python)",
            relativePaths: ["Library/Caches/pip"],
            action: .command("pip-cache-purge"),
            risk: .green,
            consequence: "Le cache est effacé pour de bon. "
                + "Les prochaines installations téléchargeront de nouveau les paquets.",
            reversibility: .permanent,
            blockingProcesses: ["pip", "pip3"]
        ),
        CleanupRule(
            id: "npm",
            name: "Cache de npm (JavaScript)",
            relativePaths: [".npm/_cacache"],
            action: .command("npm-cache-clean"),
            risk: .green,
            consequence: "Le cache est effacé pour de bon. "
                + "Les prochaines installations téléchargeront de nouveau les paquets.",
            reversibility: .permanent,
            blockingProcesses: ["npm", "npx"]
        ),
        CleanupRule(
            id: "pnpm",
            name: "Réserve de paquets de pnpm (JavaScript)",
            relativePaths: ["Library/pnpm/store"],
            action: .command("pnpm-store-prune"),
            risk: .green,
            consequence: "Les paquets qu'aucun projet n'utilise sont effacés pour de bon. "
                + "Ils seront téléchargés de nouveau si besoin.",
            reversibility: .permanent,
            blockingProcesses: ["pnpm"]
        ),
        CleanupRule(
            id: "homebrew",
            name: "Anciens fichiers de Homebrew",
            relativePaths: ["Library/Caches/Homebrew"],
            action: .command("brew-cleanup"),
            risk: .green,
            consequence: "Les anciens téléchargements et les anciennes versions des logiciels "
                + "installés par Homebrew sont effacés pour de bon.",
            reversibility: .permanent,
            blockingProcesses: ["brew"]
        ),
        CleanupRule(
            id: "xcode-derived-data",
            name: "Fichiers de compilation de Xcode",
            relativePaths: ["Library/Developer/Xcode/DerivedData"],
            action: .trash,
            risk: .green,
            consequence: "La prochaine compilation sera plus longue. "
                + "La place est libérée quand la corbeille est vidée.",
            reversibility: .trash,
            blockingProcesses: ["Xcode", "xcodebuild"]
        ),
        CleanupRule(
            id: "gradle",
            name: "Cache de Gradle (Java et Android)",
            relativePaths: [".gradle/caches"],
            action: .trash,
            risk: .orange,
            consequence: "La prochaine compilation sera plus longue et demandera une connexion. "
                + "Certaines dépendances peuvent ne plus être disponibles. "
                + "La place est libérée quand la corbeille est vidée.",
            reversibility: .trash,
            blockingProcesses: ["gradle", "java"]
        ),
        CleanupRule(
            id: "maven",
            name: "Dépôt local de Maven (Java)",
            relativePaths: [".m2/repository"],
            action: .trash,
            risk: .orange,
            consequence: "Des artefacts locaux ou privés peuvent ne pas être retéléchargeables. "
                + "Les autres seront téléchargés de nouveau. "
                + "La place est libérée quand la corbeille est vidée.",
            reversibility: .trash,
            blockingProcesses: ["mvn", "java"]
        ),
    ]
}
