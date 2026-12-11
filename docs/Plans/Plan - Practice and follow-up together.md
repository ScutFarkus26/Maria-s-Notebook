# Practice and follow-up together

> **Working on it.**
> In short: on the Given sheet a child can have Practice and Follow-up both, each follow-up says "You set it" or "She chose", and the open-practice answer "Still going" reads "Keep practicing"; no schema change.

## Why

Danny, 2026-12-10, while designing the Work page: a child often practices a lesson and also has a follow-up task, and the follow-up is sometimes one she chose herself. The Given sheet allowed one or the other.

## What changed (branch `given-practice-followup`, on `up-next-running-list` dd11384ae)

- `GivenAnswers`: Practice and Follow-up no longer take each other off; Everyone's chips likewise. A child with both records as Practising on her row of the record (`LessonPresentation.outcome`), and `UpNextRecording.alsoFollowUp` / `LessonRecorder.Choices.alsoFollowUp` add her follow-up work as a second item.
- "You set it" / "She chose": a segmented choice under a child's Follow-up. "She chose" stamps the follow-up work `sourceContextType = .childChoice`, a new `WorkSourceContextType` raw value (no schema change; an older build reads it as none). Claude's work detail says "Chosen: she chose it" or "you set it".
- `PracticeAnswer.stillGoing` shows as "Keep practicing" everywhere (Given sheet, Today, the work chart and its toasts). The raw value is unchanged.

## Not checked

Compiled only; `GivenFollowUpTests` updated and extended, not run. Not seen on a device.

## What it could replace

Nothing obvious.
