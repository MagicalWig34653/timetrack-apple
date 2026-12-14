# Entscheidungen (kurze ADRs)

- 14.12.2026 – Standortautomatik: Die Ereignisse eines Besuchsschritts (Ankunft + Aufenthalt bestätigt) gehen in einem Zug in die Warteschlange (`AutomationEventQueue.enqueue(contentsOf:)`). Grund: Feedback AAR2jbmkh2BBjIlZrK5s3lU – ein gleichzeitiger Abgleich reihte die Abfahrt zwischen Ankunft und Bestätigung ein, der Server ignorierte die Bestätigung, es wurde nichts gebucht. Siehe `docs/handoffs/5D392604-apple.md`.
