import { createBrowserRouter } from 'react-router';
import { Layout } from '@/components/layout/Layout';
import { HomePage } from '@/pages/HomePage';
import { CatalogPage } from '@/pages/CatalogPage';
import { CourseDetailPage } from '@/pages/CourseDetailPage';
import { PathsPage } from '@/pages/PathsPage';
import { AboutPage } from '@/pages/AboutPage';
import { GetStartedPage } from '@/pages/GetStartedPage';
import { SignInPage } from '@/pages/SignInPage';
import { NotFoundPage } from '@/pages/NotFoundPage';

/** All routes. Every page renders inside the shared Layout (header + footer). */
export const router = createBrowserRouter([
  {
    element: <Layout />,
    children: [
      { path: '/', element: <HomePage /> },
      { path: '/courses', element: <CatalogPage /> },
      { path: '/courses/:slug', element: <CourseDetailPage /> },
      { path: '/paths', element: <PathsPage /> },
      { path: '/about', element: <AboutPage /> },
      { path: '/get-started', element: <GetStartedPage /> },
      { path: '/sign-in', element: <SignInPage /> },
      { path: '*', element: <NotFoundPage /> },
    ],
  },
]);
