# Commit messages

Every commit in Tailwind follows the same shape, so the history reads like a
build log of the app.

```
<type>(<scope>): <what changed, imperative, under 72 characters>

Why:
- The problem or goal, in a sentence or two.

What:
- The changes, one bullet each, in plain words.

Notes:
- Optional: how to test, known gaps, follow-ups.
```

## Types

| Type       | Use for                                              |
|------------|------------------------------------------------------|
| `feat`     | A new feature people can see or use                  |
| `fix`      | A bug fix or a build error fix                       |
| `polish`   | Visual, motion, copy or feel improvements            |
| `refactor` | Code reshaped without changing what the app does     |
| `docs`     | README, changelog, guides                            |
| `build`    | Project settings, targets, versions, signing         |
| `chore`    | Housekeeping that isn't any of the above             |

## Scopes

`search`, `results`, `trip`, `trips`, `ask`, `map`, `widget`,
`notifications`, `onboarding`, `settings`, `engine` (FlightKit), `design`,
`app` (app-wide), `project` (Xcode project).

## Examples

```
feat(map): draw the route with a plane flying along it

Why:
- Picking a destination should feel like the trip comes to life.

What:
- Route draws from origin to destination over 1.6 s
- A plane rides the leading edge, then the end dot pops in with a haptic

Notes:
- Uses MapKit geodesic polylines, so date-line routes stay whole
```

```
build(project): version 2.5 (build 4)
```

Small commits can skip the body, but anything a reader might wonder about
gets a Why.
