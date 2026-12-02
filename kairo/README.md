# KAIRO: Phase 1 frontend foundation

`learn(); build(); repeat();`

KAIRO is an online learning platform for practical digital skills: software development,
cybersecurity, networking, cloud computing and IT fundamentals. This folder is **Phase 1**:
a complete, navigable frontend running on mock data.

> **Status:** preview build. All courses, curricula and instructor profiles are **sample
> data**. Instructors are clearly marked as placeholders. There are no accounts, payments,
> enrolments or backend. Every action that would need one tells the visitor so and stores nothing.

## Run

```bash
cd kairo
npm install
npm run dev        # http://localhost:5173
```

```bash
npm run build      # typecheck + production build into dist/
npm run preview    # serve the build on http://localhost:4173
```

The app uses client-side routing (`/courses/:slug` and so on). When deploying `dist/`, configure the
host to serve `index.html` for unknown paths (an SPA fallback).

## Stack

React 19 + TypeScript + Vite, React Router 7, plain CSS (design tokens + CSS Modules),
lucide-react icons, and self-hosted variable fonts (Bricolage Grotesque, Plus Jakarta Sans,
JetBrains Mono) via Fontsource. There is no CSS framework and no external requests at runtime.

## Structure

```
src/
  app/                 App + router (all routes in router.tsx)
  styles/
    tokens.css         Design tokens: colour, type, spacing, radius, elevation
    base.css           Reset, focus style, utilities, category tone classes
  types/catalog.ts     Domain types (mirror the future API shapes)
  data/                ★ Mock data: categories, courses, instructors, learning paths
  lib/
    catalog.ts         Derived data (durations, lesson counts, path expansion)
    filterCourses.ts   Pure search / filter / sort + URL <-> filter mapping
    format.ts          Duration and label formatting
  services/
    catalogService.ts  ★ The only data access point for pages (async; swap for API in Phase 2)
    enrolmentService.ts ★ Enrolment/purchase seam (returns "unavailable" in Phase 1)
  hooks/               useResource (loading/error/cache), useDocumentTitle
  components/
    brand/Logo         Wordmark with graduation cap resting on the O
    layout/            Header (+ mobile menu), Footer, Layout, PageHeader
    ui/                Button, Badge, Dialog, EmptyState, Skeleton, SectionHeader, CategoryIcon
    course/            CourseCard, CourseGrid, CourseCover, CategoryCard, PathCard,
                       Curriculum, EnrolPanel, InstructorChip
    catalog/           SearchInput, FilterPanel, FilterSheet (mobile)
    home/              HeroVisual
  pages/               Home, Catalog, CourseDetail, Paths, About, GetStarted, SignIn, NotFound
```

## Routes

| Path | Page |
|---|---|
| `/` | Homepage |
| `/courses` | Course catalogue. Filters live in the URL, e.g. `/courses?category=cybersecurity&level=Beginner&access=free&q=linux&sort=shortest` |
| `/courses/:slug` | Course detail |
| `/paths` | Learning paths (`/paths#become-a-web-developer` deep-links to one) |
| `/about` | About KAIRO |
| `/get-started` | Two-question course finder (local state only) |
| `/sign-in` | Sign-in screen preview (validates locally; accounts not live) |
| anything else | 404 |

## Editing content

- **Courses:** `src/data/courses.ts`. Duration and lesson counts are calculated from the
  curriculum, so they never drift. Set `featured: true` to show a course on the homepage (six works best).
- **Learning paths:** `src/data/paths.ts` (ordered course slugs; an unknown slug throws at startup).
- **Instructors:** `src/data/instructors.ts`. Set `isPlaceholder: false` once a profile is real.
- **Logo:** `src/components/brand/Logo.tsx`. Every page uses this component, so a supplied logo
  asset can be swapped in there once.

## Design system notes

- Colour, type and spacing come only from `tokens.css`. Each learning area has a tone
  (`.tone-software`, `.tone-security`, and so on) exposing `--tone`, `--tone-tint` and `--tone-ink`.
- Focus is always visible (`:focus-visible` ring). Touch targets are at least 40–44px. Motion respects
  `prefers-reduced-motion`.
- Course artwork is generated (category colour, glyph and a code-style label), so there are no image
  files to break.

## Phase 2 integration points

1. Replace the bodies in `services/catalogService.ts` with API calls (same signatures).
2. Implement `services/enrolmentService.ts` against real accounts and enrolment. The UI already routes
   every enrol/purchase action through it.
3. Swap the sign-in form's local handler for real authentication.
