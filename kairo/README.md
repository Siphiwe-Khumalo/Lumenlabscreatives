# KAIRO: frontend (Phases 1 and 2)

`learn(); build(); repeat();`

KAIRO is an online learning platform for practical digital skills: software development,
cybersecurity, networking, cloud computing and IT fundamentals. **Phase 1** is the public site and
catalogue. **Phase 2** adds a demo student experience: lessons, exercises, quizzes, progress and certificates.

> **Status:** preview build. All courses, curricula and instructor profiles are **sample
> data**. Instructors are clearly marked as placeholders. There are no accounts, payments or backend.
> Demo enrolment and progress are stored only in the visitor’s browser, and the demo is always labelled.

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
  types/learning.ts    Lesson, exercise, quiz and student-state types
  data/                ★ Mock data: categories, courses, instructors, learning paths
  lib/
    catalog.ts         Derived data (durations, lesson counts, path expansion)
    filterCourses.ts   Pure search / filter / sort + URL <-> filter mapping
    format.ts          Duration, date and label formatting
    learning.ts        Lookups for courses that have lessons
    progress.ts        ★ All progress rules (pure functions; no stored percentages)
  services/
    catalogService.ts  ★ The only data access point for pages (async; swap for API in Phase 3)
    enrolmentService.ts ★ Enrolment/purchase seam (demo enrolment only)
    studentStore.ts    ★ Demo session and every action that changes progress
    studentRepository.ts ★ Where student state is stored (localStorage; swap for API in Phase 3)
    exerciseRunner.ts  ★ Sandboxed code execution (swap or extend per language)
  hooks/               useResource (loading/error/cache), useDocumentTitle
  components/
    brand/Logo         Wordmark with graduation cap resting on the O
    layout/            Header (+ mobile menu), Footer, Layout, PageHeader
    ui/                Button, Badge, Dialog, EmptyState, Skeleton, SectionHeader, CategoryIcon
    course/            CourseCard, CourseGrid, CourseCover, CategoryCard, PathCard,
                       Curriculum, EnrolPanel, InstructorChip
    catalog/           SearchInput, FilterPanel, FilterSheet (mobile)
    home/              HeroVisual
    learning/          LessonContent, DiagramView, CodeExercise, Quiz, QuestionCard, CourseNavigation
    student/           DemoBar, RequireDemo, CourseProgressCard, ActivityChart
  pages/               Home, Catalog, CourseDetail, Paths, About, GetStarted, SignIn, NotFound
```

## Routes

| Path | Page |
|---|---|
| `/` | Homepage |
| `/courses` | Course catalogue. Filters live in the URL, e.g. `/courses?category=cybersecurity&level=Beginner&access=free&q=linux&sort=shortest` |
| `/courses/:slug` | Course detail |
| `/paths` | Learning paths (`/paths#become-a-web-developer` deep-links to one) |
| `/paths/:slug` | Learning path: sequence, skills and progress |
| `/demo` | Enter the demo (sample student or fresh start) |
| `/dashboard`, `/my-learning`, `/profile` | Student pages (demo only) |
| `/certificates`, `/certificates/:reference` | Certificates, with print layout (demo only) |
| `/learn/:courseSlug/:lessonId` | Learning environment; without a lesson it resumes (demo only) |
| `/about` | About KAIRO |
| `/get-started` | Two-question course finder (local state only) |
| `/sign-in` | Sign-in screen preview (validates locally; accounts not live) |
| anything else | 404 |

## Editing content

- **Lessons:** `src/data/learning/*.ts`, using the helpers in `build.ts`. Lesson ids are used in URLs and saved
  progress, so do not change them casually. A course is available once all its lessons have content;
  until then it shows as “Coming soon”, cannot be joined, and is never featured or recommended.
- **Exercises:** each has starter code, a solution, hints and requirement tests. The solution must pass every test.
- **Demo student:** `src/data/demoStudent.ts` seeds events only; every figure is calculated.
- **Courses:** `src/data/courses.ts`. Duration and lesson counts are calculated from the
  curriculum, so they never drift. Set `featured: true` to show an available course on the homepage (six works best).
  Keep one course per subject. When courses merge, add the old slug to `movedCourses` so its links redirect.
- **Networking scope:** Introduction to Computer Networks covers how networks are built (types, topologies,
  components, architecture). Networking Fundamentals covers how devices communicate (protocols, IP addressing,
  ports, DNS, DHCP). Keep lessons on their own side of that line.
- **Site copy:** describe only what is implemented. There are no video lessons, and not every course has a project.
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

## How Phase 2 works

- **Progress:** components call `studentStore`; it saves facts (opened, completed, scores) through a
  `StudentRepository`. Screens calculate percentages with `lib/progress.ts`, so they always agree.
- **Completion:** readings and tasks are marked complete by the student. Coding lessons need every requirement,
  and quizzes need 70%. Finishing every lesson issues the certificate.
- **Exercises:** code runs in an iframe sandbox with an opaque origin and no network. JavaScript runs in a Web
  Worker inside it with a 3-second limit and no DOM. HTML/CSS previews block scripts in student code.
- **The demo is not access control.** `RequireDemo` only checks that a demo student exists.

## Phase 3 integration points

1. Replace `localStudentRepository` with an API-backed repository. It is synchronous today, so add a loading
   state to the store when it becomes remote.
2. Replace the bodies in `services/catalogService.ts` with API calls, and load lesson content on demand.
3. Implement `services/enrolmentService.ts` against real accounts, and swap the sign-in form's local handler.
4. Move quiz scoring, exercise checking, completion and certificate issue to the server. In the browser they can
   be edited by the visitor, so they prove nothing.
5. Add certificate verification and an execution service for exercises that need a DOM or other languages.
