import Foundation

/// A section of an official exam guide. `id` is what `ExamQuestion.domain` stores, and `weight` is the
/// section's share of the real exam, not of this bank. Copied from the web app's lib/domains.ts.
nonisolated struct Domain: Identifiable, Sendable {
    let id: Int
    let name: String
    let title: String
    let weight: Int
    let blurb: String
}

nonisolated struct ExamBank: Sendable {
    let code: String
    let title: String
    let subtitle: String
    let file: String
    let saveName: String
    let bookmarkKind: BookmarkKind
    let domains: [Domain]

    static let pmle = ExamBank(
        code: "PMLE", title: "Professional ML Engineer", subtitle: "Google Cloud certification",
        file: "questions.json", saveName: "pmle-practice", bookmarkKind: .pmle,
        domains: [
            Domain(id: 1, name: "Low-code", title: "Architecting low-code AI solutions", weight: 13,
                   blurb: "BigQuery ML, AutoML, pre-trained AI APIs, Model Garden."),
            Domain(id: 2, name: "Data & collab", title: "Collaborating within and across teams to manage data and models",
                   weight: 16, blurb: "Data prep, PII, Feature Store, notebooks, experiments, evaluation metrics."),
            Domain(id: 3, name: "Training", title: "Scaling prototypes into ML models", weight: 21,
                   blurb: "Model choice, custom training, tuning, training hardware, distribution."),
            Domain(id: 4, name: "Serving", title: "Serving and scaling models", weight: 20,
                   blurb: "Endpoints, containers, Model Registry, rollout, latency, edge."),
            Domain(id: 5, name: "Pipelines", title: "Automating and orchestrating ML pipelines", weight: 18,
                   blurb: "Vertex AI Pipelines, Kubeflow, TFX, retraining, CI/CD/CT."),
            Domain(id: 6, name: "Monitoring", title: "Monitoring AI solutions", weight: 13,
                   blurb: "Drift and skew detection, explainability, bias, securing AI systems."),
        ])

    static let aif = ExamBank(
        code: "AWS", title: "AI Practitioner", subtitle: "AWS Certified AI Practitioner (AIF-C01)",
        file: "aif-questions.json", saveName: "aif-practice", bookmarkKind: .aif,
        domains: [
            Domain(id: 1, name: "AI & ML", title: "Fundamentals of AI and ML", weight: 20,
                   blurb: "Learning types, use cases, AWS AI services, the ML lifecycle, model metrics."),
            Domain(id: 2, name: "Generative AI", title: "Fundamentals of Generative AI", weight: 24,
                   blurb: "Tokens, embeddings, model types, capabilities and limits, Bedrock, Amazon Q, pricing."),
            Domain(id: 3, name: "Foundation models", title: "Applications of Foundation Models", weight: 28,
                   blurb: "Model selection, inference parameters, RAG, agents, prompting, fine-tuning, evaluation."),
            Domain(id: 4, name: "Responsible AI", title: "Guidelines for Responsible AI", weight: 14,
                   blurb: "Bias and fairness, Guardrails, Clarify, transparency, explainability, legal risks."),
            Domain(id: 5, name: "Security", title: "Security, Compliance, and Governance for AI Solutions", weight: 14,
                   blurb: "IAM, encryption, PrivateLink, Macie, CloudTrail, Audit Manager, data governance."),
        ])
}

/// A section's score is coloured against this: at or above reads strong, below reads weak.
nonisolated let passMark = 70

nonisolated enum Sections {
    /// The keys of the selected sections, or nil (the whole bank) when none are selected or none match.
    static func cut(_ questions: [ExamQuestion], sections: [Int]) -> Set<String>? {
        if sections.isEmpty { return nil }
        let wanted = Set(sections)
        let keys = Set(questions.filter { wanted.contains($0.domain) }.map(\.key))
        return keys.isEmpty ? nil : keys
    }
}
