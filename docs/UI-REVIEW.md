# Tendelm UI review

## What I would change next

| Priority | Current experience | Proposed change | How to tell it helped |
| --- | --- | --- | --- |
| 1. Backup review | The preview counts records. An older backup can replace a matching tracker’s start and reset history. | Keep the short counts, then show a collapsible list of changed trackers. For example, “Coffee · 12 resets on this phone → 7 in backup.” Show this before the import button. | With one new tracker and one older matching tracker, a person can name which history would shrink. Canceling leaves both histories untouched. JSON, CSV and pasted input agree. |
| 2. Today at a glance | List and Cards already offer one-tap logging. Someone with a long list must scan it to see how much is left. | Add a compact scheduled count beside the existing heading, such as “3 of 5 done.” Keep items in the order the user chose. Make named actions such as “Add five minutes to Reading” available to VoiceOver. | A person can see what remains, log one entry, and immediately see the count update. Check partial progress, non-daily schedules, custom day start and an empty schedule. |
| 3. Recently Deleted | Items are recoverable for 30 days. If one selected record already exists after a backup import, a batch restore can stop with a generic conflict. | Name the conflicting item in the selection and offer to deselect it. After a successful soft deletion, make Recently Deleted reachable from the feedback. | Restore two selected items when one ID already exists. The user can recover the eligible one on the next attempt and the original record keeps its history. |
| 4. Overview history | The matrix lets people edit individual dates. At a glance, color must carry several meanings, and adjacent cells can be hard to distinguish. | Distinguish missed, unscheduled and partial days with a second cue. Offer a concise spoken row summary and keep exact per-day edits available. | Someone using grayscale or VoiceOver can distinguish the three states and edit the intended habit and date without changing its neighbor. |
| 5. Scheduled trackers | A future tracker already counts down. On a card the absolute date can be more useful than a long interval, especially several weeks out. | Add a short localized start date to future cards. Let the existing start boundary switch the card to elapsed time. | Check a future start across daylight saving, then background and resume after it begins. The date, elapsed value and reset button agree. |

Start with the backup review because choosing the wrong history has lasting consequences. For a change the user sees every day, start with Today’s count. Test both ideas with real tasks before changing navigation or adding another tab.

## Research behind these choices

- Streaks shows due tasks and a remaining count in Up Next. Tendelm already has a scheduled section and manual ordering, so a count fits without moving a row after a tap. [Streaks Up Next](https://streaks.app/help/what-is-the-up-next-screen/)
- Habitify documents quick actions that vary by habit type, with more options available on the same entry. Tendelm can make its existing toggle, counter and timer actions easier to recognize while preserving one-tap logging. [Habitify progress entry](https://intercom.help/habitify-app/en/articles/9387661-record-progress-on-a-good-habit)
- Apple recommends focusing data displays on the information needed for a decision and providing context and accessibility labels. For Tendelm’s history, that decision is often “Did I record this on the correct day?” [Apple Charts guidance](https://developer.apple.com/design/human-interface-guidelines/charts)
- Apple’s feedback and undo guidance supports making outcomes and recovery actions easy to discover. An item-level backup preview and a direct recovery action make those principles concrete. [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback) · [Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo)

These are proposals from reviewing the implementation and published guidance. The acceptance criteria describe future usability checks.
