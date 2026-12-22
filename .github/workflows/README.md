flowchart LR
  subgraph CI["CI — gitops-ci.yml"]
    direction TB
    PR["Pull request"] --> Checks["Format → Validate all roots → Checkov"]
    Checks --> Gate{"Required checks, reviews,<br/>and conversations satisfied?"}
    Gate -->|No| Fix["Resolve issues"]
    Fix --> PR
    Gate -->|Yes| Merge["Merge to main"]
  end

  subgraph CD["CD — gitops-cd.yml"]
    direction TB
    Merge --> DevPlan["Plan dev"]
    Dispatch["Manual dispatch<br/>choose environment/action"] --> Plan["Plan selected environment"]
    Plan --> ApplyChoice{"Apply selected?"}
    ApplyChoice -->|No| Artifact["Save short-lived plan"]
    ApplyChoice -->|Yes| Approval["Environment approval"]
    Approval --> Apply["Apply that exact plan"]
    Schedule["Daily schedule"] --> Drift["Drift check<br/>dev / staging / production"]
  end
