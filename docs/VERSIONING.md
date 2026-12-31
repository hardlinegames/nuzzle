# Versioning

Nuzzle uses a four-part version number: **`YY.Major.Minor.Patch`**, for example `26.1.0.10`.
The current version is **26.1.0.10**.

| Part | When it changes |
| --- | --- |
| `YY` | The calendar year: 2026 is `26`, 2027 is `27`, and so on. It only records which year the release comes from. |
| `Major` | Only for very large changes. Ask the project owner before changing it. |
| `Minor` | Larger updates that add several new things. |
| `Patch` | Most updates, including updates that add a few things. |

## Rules

- The year changes only when the calendar year changes. Major and Minor never change because of the year.
- If `26.2.8.45` is the last update of 2026, the next patch in 2027 is `27.2.8.46`. Major and Minor stay the same.
- Major changes only for very large new things, and only after asking the project owner first.
- Minor changes for larger updates that add several new features.
- Patch changes for most updates, including updates that add small features.
- When a new Minor starts, Patch starts at 10: `.10`, then `.11`, `.12`, and so on. A new Minor does not start at `.1`.
- The current version is `26.1.0.10`: year 26, Major 1, Minor 0, Patch 10.

## Examples

| Change | New version |
| --- | --- |
| Patch update in 2026 | `26.1.0.11` |
| Next patch in 2027, no Minor change | `27.1.0.12` |
| Minor update with several new features in 2027 | `27.1.1.10` |
| Next patch for that Minor in 2027 | `27.1.1.11` |

## Source of truth

The version lives in `const VERSION` in [src/main.blood](../src/main.blood).
Keep `package.blood`, the end-to-end test (`tests/e2e.sh`), and all documentation in sync with it.
