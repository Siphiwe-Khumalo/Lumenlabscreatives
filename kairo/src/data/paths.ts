import type { LearningPath } from '@/types/catalog';

/** Structured learning journeys. Course order matters; every course here has lessons. */
export const learningPaths: LearningPath[] = [
  {
    slug: 'become-a-web-developer',
    title: 'Web Development',
    tagline: 'From your first line of code to a website of your own.',
    description:
      'Start with how programmers think, then learn the three languages of the web and bring them together in a personal website.',
    outcome: 'Plan, build and style a responsive website, and explain how to publish it.',
    tone: 'software',
    icon: 'software-development',
    courses: [
      'introduction-to-programming',
      'html-fundamentals',
      'css-fundamentals',
      'javascript-fundamentals',
      'building-your-first-website',
    ],
  },
  {
    slug: 'start-your-cybersecurity-journey',
    title: 'Cybersecurity',
    tagline: 'Learn to think like a defender, one layer at a time.',
    description:
      'Find out what security protects, learn how networks carry data, then study the principles and threats every defender needs to know.',
    outcome: 'Recognise common threats, apply security principles and explain how weaknesses are managed.',
    tone: 'security',
    icon: 'cybersecurity',
    courses: [
      'introduction-to-cybersecurity',
      'networking-fundamentals',
      'security-principles',
      'introduction-to-threats-and-vulnerabilities',
    ],
  },
  {
    slug: 'master-networking-fundamentals',
    title: 'Networking',
    tagline: 'Understand, plan and troubleshoot real networks.',
    description:
      'Go from how computers connect, to the devices and addresses they use, to dividing networks and fixing problems methodically.',
    outcome: 'Design simple networks, plan addressing and troubleshoot connectivity issues.',
    tone: 'networking',
    icon: 'networking',
    courses: [
      'introduction-to-computer-networks',
      'network-devices',
      'ip-addressing',
      'subnetting-fundamentals',
      'network-troubleshooting-fundamentals',
    ],
  },
  {
    slug: 'begin-your-cloud-computing-journey',
    title: 'Cloud Computing',
    tagline: 'From what the cloud is to keeping it secure.',
    description:
      'Learn what cloud computing means, compare service models, explore the building blocks, and finish with the security essentials.',
    outcome: 'Choose suitable cloud services, sketch a resilient design and spot common security mistakes.',
    tone: 'cloud',
    icon: 'cloud-computing',
    courses: [
      'introduction-to-cloud-computing',
      'cloud-service-models',
      'cloud-infrastructure-fundamentals',
      'introduction-to-cloud-security',
    ],
  },
];
