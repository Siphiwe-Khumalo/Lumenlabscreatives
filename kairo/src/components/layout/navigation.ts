/** Primary site navigation, shared by the header, mobile menu and footer. */
export const primaryNav = [
  { to: '/', label: 'Home', end: true },
  { to: '/courses', label: 'Explore Courses', end: false },
  { to: '/paths', label: 'Learning Paths', end: false },
  { to: '/about', label: 'About', end: false },
] as const;
