import type { LearningPath } from '@/types/catalog';

/** Structured learning journeys. Course order matters. */
export const learningPaths: LearningPath[] = [
  {
    slug: 'become-a-web-developer',
    title: 'Become a Web Developer',
    tagline: 'From your first web page to a working full-stack app.',
    description:
      'Start with the building blocks of the web, add programming and version control, then build modern interfaces and the APIs behind them.',
    outcome: 'Build and publish responsive websites and a small full-stack application.',
    tone: 'software',
    icon: 'software-development',
    courses: [
      'web-foundations-html-css',
      'javascript-essentials',
      'version-control-with-git',
      'building-interfaces-with-react',
      'rest-apis-with-nodejs',
    ],
  },
  {
    slug: 'start-your-cybersecurity-journey',
    title: 'Start Your Cybersecurity Journey',
    tagline: 'Learn to think like a defender, one layer at a time.',
    description:
      'Security builds on everything else, so this path starts with how computers, Linux and networks work before moving on to threats, web security and incident response.',
    outcome: 'Recognise common threats, secure systems and take part in a structured incident response.',
    tone: 'security',
    icon: 'cybersecurity',
    courses: [
      'how-computers-work',
      'linux-command-line-for-security',
      'networking-fundamentals',
      'cybersecurity-fundamentals',
      'web-application-security',
      'introduction-to-incident-response',
    ],
  },
  {
    slug: 'master-networking-fundamentals',
    title: 'Master Networking Fundamentals',
    tagline: 'Understand, design and troubleshoot real networks.',
    description:
      'Go from how a single computer connects to designing address plans and solving network problems methodically.',
    outcome: 'Design simple networks, plan addressing and troubleshoot connectivity issues.',
    tone: 'networking',
    icon: 'networking',
    courses: [
      'how-computers-work',
      'networking-fundamentals',
      'ip-addressing-and-subnetting',
      'network-troubleshooting',
    ],
  },
  {
    slug: 'begin-your-cloud-computing-journey',
    title: 'Begin Your Cloud Computing Journey',
    tagline: 'From operating systems to your first live cloud deployment.',
    description:
      'Build the system and networking knowledge cloud work depends on, then learn cloud concepts, containers and deployment.',
    outcome: 'Containerise an application and deploy it to the cloud with monitoring in place.',
    tone: 'cloud',
    icon: 'cloud-computing',
    courses: [
      'operating-systems-essentials',
      'networking-fundamentals',
      'cloud-computing-foundations',
      'containers-with-docker',
      'deploy-your-first-cloud-app',
    ],
  },
];
