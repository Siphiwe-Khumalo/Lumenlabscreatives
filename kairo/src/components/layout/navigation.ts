/** Primary site navigation, shared by the header, mobile menu and footer. */
export const primaryNav = [
  { to: '/', label: 'Home', end: true },
  { to: '/courses', label: 'Explore Courses', end: false },
  { to: '/paths', label: 'Learning Paths', end: false },
  { to: '/about', label: 'About', end: false },
] as const;

/** Header navigation while the demo learning environment is open. Profile sits beside it. */
export const studentNav = [
  { to: '/dashboard', label: 'Dashboard', end: false },
  { to: '/my-learning', label: 'My Learning', end: false },
  { to: '/courses', label: 'Explore Courses', end: false },
  { to: '/paths', label: 'Learning Paths', end: false },
  { to: '/certificates', label: 'Certificates', end: false },
] as const;
