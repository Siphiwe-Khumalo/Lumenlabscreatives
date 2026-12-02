import { createBrowserRouter } from 'react-router';
import { LearnLayout } from '@/components/layout/LearnLayout';
import { Layout } from '@/components/layout/Layout';
import { RequireDemo } from '@/components/student/RequireDemo';
import { HomePage } from '@/pages/HomePage';
import { CatalogPage } from '@/pages/CatalogPage';
import { CourseDetailPage } from '@/pages/CourseDetailPage';
import { PathsPage } from '@/pages/PathsPage';
import { PathDetailPage } from '@/pages/PathDetailPage';
import { AboutPage } from '@/pages/AboutPage';
import { GetStartedPage } from '@/pages/GetStartedPage';
import { SignInPage } from '@/pages/SignInPage';
import { DemoPage } from '@/pages/DemoPage';
import { DashboardPage } from '@/pages/DashboardPage';
import { MyLearningPage } from '@/pages/MyLearningPage';
import { CertificatesPage } from '@/pages/CertificatesPage';
import { CertificatePage } from '@/pages/CertificatePage';
import { ProfilePage } from '@/pages/ProfilePage';
import { LearnPage } from '@/pages/LearnPage';
import { NotFoundPage } from '@/pages/NotFoundPage';

/**
 * All routes. Pages render inside the shared Layout (header + footer), except
 * lessons, which use the focused LearnLayout. Student pages need an open demo.
 */
export const router = createBrowserRouter([
  {
    element: <Layout />,
    children: [
      { path: '/', element: <HomePage /> },
      { path: '/courses', element: <CatalogPage /> },
      { path: '/courses/:slug', element: <CourseDetailPage /> },
      { path: '/paths', element: <PathsPage /> },
      { path: '/paths/:slug', element: <PathDetailPage /> },
      { path: '/about', element: <AboutPage /> },
      { path: '/get-started', element: <GetStartedPage /> },
      { path: '/sign-in', element: <SignInPage /> },
      { path: '/demo', element: <DemoPage /> },
      {
        element: <RequireDemo />,
        children: [
          { path: '/dashboard', element: <DashboardPage /> },
          { path: '/my-learning', element: <MyLearningPage /> },
          { path: '/certificates', element: <CertificatesPage /> },
          { path: '/certificates/:reference', element: <CertificatePage /> },
          { path: '/profile', element: <ProfilePage /> },
        ],
      },
      { path: '*', element: <NotFoundPage /> },
    ],
  },
  {
    element: <LearnLayout />,
    children: [
      {
        element: <RequireDemo />,
        children: [
          { path: '/learn/:courseSlug', element: <LearnPage /> },
          { path: '/learn/:courseSlug/:lessonId', element: <LearnPage /> },
        ],
      },
    ],
  },
]);
