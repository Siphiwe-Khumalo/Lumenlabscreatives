import type { Course, CurriculumModule, Lesson, LessonType } from '@/types/catalog';
import { cloudCourses } from './learning/cloud';
import { cybersecurityCourses } from './learning/cybersecurity';
import { networkingCourses, networkingFundamentals } from './learning/networking';
import { webDevelopmentCourses } from './learning/webDevelopment';

/**
 * SAMPLE COURSE CATALOGUE (mock data).
 *
 * Courses with lessons live in src/data/learning and are added at the end of
 * this list. The others have a curriculum outline only, so the site shows them
 * as "Coming soon". Keep one course per subject.
 *
 * This is the single source of truth for course content in the frontend.
 * Course duration and lesson counts are derived from the curriculum, so they
 * stay consistent when lessons change. In Phase 3 this file is replaced by
 * API responses with the same shape (see src/types/catalog.ts).
 */

const l = (title: string, type: LessonType, minutes: number): Lesson => ({ title, type, minutes });
const m = (title: string, summary: string, lessons: Lesson[]): CurriculumModule => ({ title, summary, lessons });

export const courses: Course[] = [
  /* ---------------------------------------------------------------- Software */
  {
    slug: 'python-for-beginners',
    title: 'Python for Absolute Beginners',
    summary: 'Learn to code with Python through short lessons and small programs you can run yourself.',
    description:
      'Python reads almost like plain English, which makes it a great first language. This course takes you from printing your first line to writing small tools that automate everyday tasks, with an exercise after every concept.',
    category: 'software-development',
    level: 'Beginner',
    access: 'free',
    instructorId: 'tba-software',
    objectives: [
      'Write and run Python programs',
      'Use variables, conditions, loops and functions',
      'Work with lists, dictionaries and files',
      'Automate a simple everyday task',
    ],
    skills: ['Python', 'Programming fundamentals', 'Data structures', 'File handling', 'Automation'],
    prerequisites: ['No prior coding experience needed'],
    curriculum: [
      m('Getting started', 'Set up and say hello.', [
        l('Why Python?', 'reading', 6),
        l('Running your first program', 'exercise', 10),
      ]),
      m('Core building blocks', 'The ideas every program uses.', [
        l('Variables and input', 'exercise', 14),
        l('Conditions', 'exercise', 14),
        l('Loops', 'exercise', 16),
        l('Check your understanding', 'quiz', 6),
      ]),
      m('Organising code', 'Functions and modules.', [
        l('Writing functions', 'exercise', 16),
        l('Using the standard library', 'reading', 10),
      ]),
      m('Working with data', 'Lists, dictionaries and files.', [
        l('Lists and dictionaries', 'exercise', 18),
        l('Reading and writing files', 'exercise', 15),
        l('Project: a file organiser script', 'project', 35),
      ]),
    ],
  },
  {
    slug: 'version-control-with-git',
    title: 'Version Control with Git',
    summary: 'Track your work, undo mistakes and collaborate on code using Git and GitHub.',
    description:
      'Git is how developers save, share and review their work. You will learn the everyday commands, understand what is really happening behind them, and practise the branch-and-merge workflow used by teams.',
    category: 'software-development',
    level: 'Beginner',
    access: 'free',
    instructorId: 'tba-software',
    objectives: [
      'Explain what version control is and why teams rely on it',
      'Commit, branch and merge with confidence',
      'Resolve a simple merge conflict',
      'Collaborate through pull requests on GitHub',
    ],
    skills: ['Git', 'GitHub', 'Branching', 'Pull requests', 'Command line basics'],
    prerequisites: ['Basic familiarity with files and folders'],
    curriculum: [
      m('Why version control', 'The problem Git solves.', [
        l('Saving history, not just files', 'reading', 8),
        l('Installing and configuring Git', 'exercise', 10),
      ]),
      m('Everyday Git', 'The commands you will use daily.', [
        l('Init, add and commit', 'exercise', 15),
        l('Viewing history and differences', 'exercise', 12),
        l('Undoing changes safely', 'reading', 10),
      ]),
      m('Branches and teamwork', 'Work in parallel without chaos.', [
        l('Branching and merging', 'exercise', 18),
        l('Resolving a merge conflict', 'exercise', 15),
        l('Pull requests and code review', 'reading', 12),
        l('Check your understanding', 'quiz', 6),
      ]),
    ],
  },
  {
    slug: 'building-interfaces-with-react',
    title: 'Building Interfaces with React',
    summary: 'Create modern, component-based web apps with React, state and data fetching.',
    description:
      'React is one of the most widely used tools for building user interfaces. Building on your JavaScript knowledge, you will learn to think in components, manage state, fetch data and structure a small app that you could grow into a real product.',
    category: 'software-development',
    level: 'Intermediate',
    access: 'premium',
    instructorId: 'tba-software',
    objectives: [
      'Break an interface into reusable components',
      'Manage state and side effects with hooks',
      'Fetch, display and handle loading and error states for remote data',
      'Add routing to build a multi-page app',
    ],
    skills: ['React', 'Components', 'Hooks', 'State management', 'Routing', 'Data fetching'],
    prerequisites: ['JavaScript Fundamentals or equivalent experience', 'Comfortable with HTML and CSS'],
    curriculum: [
      m('Thinking in components', 'From page to component tree.', [
        l('Why component-based UI', 'reading', 10),
        l('Your first components and props', 'exercise', 20),
        l('Rendering lists and conditions', 'exercise', 18),
      ]),
      m('State and interactivity', 'Make components respond.', [
        l('useState in practice', 'exercise', 20),
        l('Forms and controlled inputs', 'exercise', 20),
        l('Lifting state up', 'reading', 12),
        l('Check your understanding', 'quiz', 8),
      ]),
      m('Effects and data', 'Talk to the outside world.', [
        l('useEffect without the pitfalls', 'reading', 15),
        l('Fetching data with loading and error states', 'exercise', 25),
      ]),
      m('Multi-page apps', 'Routing and structure.', [
        l('Client-side routing', 'exercise', 20),
        l('Organising a growing codebase', 'reading', 12),
        l('Project: a course browser app', 'project', 60),
      ]),
    ],
  },
  {
    slug: 'rest-apis-with-nodejs',
    title: 'Build REST APIs with Node.js',
    summary: 'Design and build back-end APIs that power web and mobile apps.',
    description:
      'Learn how the server side of an application works. You will design REST endpoints, handle requests and validation, connect to a database and protect routes, ending with a small API you can connect to any front end.',
    category: 'software-development',
    level: 'Intermediate',
    access: 'premium',
    instructorId: 'tba-software',
    objectives: [
      'Explain how HTTP requests and responses work',
      'Design clear, consistent REST endpoints',
      'Validate input and handle errors properly',
      'Persist data in a database',
    ],
    skills: ['Node.js', 'REST', 'HTTP', 'API design', 'Validation', 'Databases'],
    prerequisites: ['JavaScript Fundamentals or equivalent', 'Basic command line use'],
    curriculum: [
      m('How APIs work', 'HTTP from the server’s point of view.', [
        l('Requests, responses and status codes', 'reading', 12),
        l('Your first Node.js server', 'exercise', 18),
      ]),
      m('Designing endpoints', 'Resources, routes and conventions.', [
        l('RESTful route design', 'reading', 12),
        l('Building CRUD routes', 'exercise', 25),
        l('Validation and error handling', 'exercise', 20),
      ]),
      m('Data and security', 'Store data and protect it.', [
        l('Connecting a database', 'exercise', 25),
        l('Authentication concepts', 'reading', 15),
        l('Check your understanding', 'quiz', 8),
        l('Project: a notes API', 'project', 50),
      ]),
    ],
  },

  /* ----------------------------------------------------------- Cybersecurity */
  {
    slug: 'linux-command-line-for-security',
    title: 'Linux Command Line for Security',
    summary: 'Get comfortable in the terminal and learn the Linux skills every security learner needs.',
    description:
      'Most servers and security tools run on Linux. This course gets you confident at the command line: navigating the file system, managing permissions and processes, reading logs and writing small shell scripts.',
    category: 'cybersecurity',
    level: 'Beginner',
    access: 'free',
    instructorId: 'tba-security',
    objectives: [
      'Navigate and manage files from the terminal',
      'Understand users, groups and file permissions',
      'Search and filter logs to find useful events',
      'Automate repetitive tasks with simple shell scripts',
    ],
    skills: ['Linux', 'Bash', 'File permissions', 'Log analysis', 'Shell scripting'],
    prerequisites: ['Basic computer use'],
    curriculum: [
      m('Terminal basics', 'Your first commands.', [
        l('Why the command line?', 'reading', 8),
        l('Moving around the file system', 'exercise', 15),
        l('Creating, copying and deleting', 'exercise', 12),
      ]),
      m('Users and permissions', 'Who can do what.', [
        l('Users, groups and sudo', 'reading', 10),
        l('Reading and changing permissions', 'exercise', 18),
        l('Check your understanding', 'quiz', 6),
      ]),
      m('Investigating a system', 'Processes, logs and search.', [
        l('Processes and services', 'exercise', 15),
        l('Finding things with grep', 'exercise', 15),
        l('Reading system logs', 'exercise', 18),
      ]),
      m('Automation', 'Let the shell do the repetitive work.', [
        l('Your first Bash script', 'exercise', 18),
        l('Project: a log summary script', 'project', 30),
      ]),
    ],
  },
  {
    slug: 'web-application-security',
    title: 'Web Application Security Essentials',
    summary: 'Learn how common web vulnerabilities work and how to prevent them in your own code.',
    description:
      'Understand the most common ways web applications are attacked, including injection, cross-site scripting and broken access control, by examining vulnerable examples in a safe practice environment and then fixing them.',
    category: 'cybersecurity',
    level: 'Intermediate',
    access: 'premium',
    instructorId: 'tba-security',
    objectives: [
      'Explain how common web vulnerabilities are exploited',
      'Identify injection and cross-site scripting flaws in code',
      'Apply secure coding practices to prevent them',
      'Review an application for access-control weaknesses',
    ],
    skills: ['Web security', 'Injection', 'XSS', 'Access control', 'Secure coding', 'Security testing'],
    prerequisites: ['Introduction to Cybersecurity', 'Basic HTML and JavaScript'],
    curriculum: [
      m('How web apps are attacked', 'The attacker’s view of a web page.', [
        l('Requests, sessions and trust', 'reading', 12),
        l('Using browser developer tools', 'exercise', 15),
      ]),
      m('Injection flaws', 'When input becomes code.', [
        l('SQL injection explained', 'reading', 14),
        l('Find and fix an injection flaw', 'exercise', 25),
      ]),
      m('Cross-site scripting', 'Untrusted content in the browser.', [
        l('Types of XSS', 'reading', 12),
        l('Output encoding in practice', 'exercise', 22),
        l('Check your understanding', 'quiz', 8),
      ]),
      m('Access control and sessions', 'Who should see what.', [
        l('Broken access control', 'reading', 12),
        l('Project: secure a vulnerable app', 'project', 50),
      ]),
    ],
  },
  {
    slug: 'introduction-to-incident-response',
    title: 'Introduction to Incident Response',
    summary: 'Learn how security teams detect, contain and recover from incidents, step by step.',
    description:
      'When something goes wrong, a calm, structured response matters. This course walks through the incident response lifecycle using realistic scenarios: triaging alerts, collecting evidence, containing damage and writing a clear post-incident report.',
    category: 'cybersecurity',
    level: 'Advanced',
    access: 'premium',
    instructorId: 'tba-security',
    objectives: [
      'Describe each phase of the incident response lifecycle',
      'Triage alerts and decide what to investigate first',
      'Collect and preserve evidence correctly',
      'Write a clear post-incident report',
    ],
    skills: ['Incident response', 'Alert triage', 'Log investigation', 'Evidence handling', 'Reporting'],
    prerequisites: ['Introduction to Cybersecurity', 'Linux Command Line for Security'],
    curriculum: [
      m('The response lifecycle', 'Preparation to lessons learned.', [
        l('Phases of incident response', 'reading', 14),
        l('Building a response plan', 'reading', 12),
      ]),
      m('Detection and triage', 'Signal versus noise.', [
        l('Reading alerts critically', 'exercise', 20),
        l('Investigating with logs', 'exercise', 25),
        l('Check your understanding', 'quiz', 8),
      ]),
      m('Containment and recovery', 'Limit the damage, restore service.', [
        l('Containment strategies', 'reading', 14),
        l('Evidence collection', 'exercise', 20),
      ]),
      m('After the incident', 'Learn and improve.', [
        l('Writing the incident report', 'reading', 12),
        l('Project: respond to a simulated incident', 'project', 60),
      ]),
    ],
  },

  /* -------------------------------------------------------------- Networking */
  networkingFundamentals,

  /* ------------------------------------------------------------------- Cloud */
  {
    slug: 'containers-with-docker',
    title: 'Containers with Docker',
    summary: 'Package applications into containers that run the same way everywhere.',
    description:
      'Containers are how modern software is shipped. You will build images, run and connect containers, manage data with volumes and describe a multi-service app with Compose, ready to deploy to the cloud.',
    category: 'cloud-computing',
    level: 'Intermediate',
    access: 'premium',
    instructorId: 'tba-cloud',
    objectives: [
      'Explain what containers are and how they differ from virtual machines',
      'Write Dockerfiles and build efficient images',
      'Run, network and persist data for containers',
      'Describe a multi-service application with Docker Compose',
    ],
    skills: ['Docker', 'Containers', 'Dockerfiles', 'Docker Compose', 'Volumes & networking'],
    prerequisites: ['Linux Command Line for Security or other terminal experience', 'Introduction to Cloud Computing'],
    curriculum: [
      m('Why containers', 'The “works on my machine” problem.', [
        l('Containers versus virtual machines', 'reading', 10),
        l('Running your first container', 'exercise', 12),
      ]),
      m('Building images', 'From code to image.', [
        l('Writing a Dockerfile', 'exercise', 20),
        l('Layers and smaller images', 'reading', 10),
        l('Check your understanding', 'quiz', 6),
      ]),
      m('Real applications', 'Data, networks and multiple services.', [
        l('Volumes and persistent data', 'exercise', 18),
        l('Container networking', 'exercise', 15),
        l('Project: a multi-service app with Compose', 'project', 45),
      ]),
    ],
  },
  {
    slug: 'deploy-your-first-cloud-app',
    title: 'Deploy Your First Cloud App',
    summary: 'Take an application from your laptop to a live, monitored deployment in the cloud.',
    description:
      'A hands-on course that ties cloud concepts together. You will provision infrastructure, deploy a containerised application, configure a domain and HTTPS, and set up basic monitoring and automated deployments.',
    category: 'cloud-computing',
    level: 'Intermediate',
    access: 'premium',
    instructorId: 'tba-cloud',
    objectives: [
      'Provision compute, storage and networking for an application',
      'Deploy a containerised app and expose it securely over HTTPS',
      'Set up basic monitoring and alerts',
      'Automate deployments with a simple pipeline',
    ],
    skills: ['Cloud deployment', 'Infrastructure setup', 'HTTPS & DNS', 'Monitoring', 'CI/CD basics'],
    prerequisites: ['Introduction to Cloud Computing', 'Containers with Docker'],
    curriculum: [
      m('Plan the deployment', 'Decide before you click.', [
        l('Choosing the right services', 'reading', 12),
        l('Sketch the architecture', 'exercise', 15),
      ]),
      m('Go live', 'From image to URL.', [
        l('Provisioning resources', 'exercise', 25),
        l('Deploying the container', 'exercise', 25),
        l('Domains and HTTPS', 'exercise', 18),
      ]),
      m('Keep it running', 'Visibility and automation.', [
        l('Logs, metrics and alerts', 'reading', 14),
        l('Automating deployments', 'exercise', 25),
        l('Check your understanding', 'quiz', 8),
        l('Project: ship and monitor your app', 'project', 50),
      ]),
    ],
  },

  /* --------------------------------------------------------- IT Fundamentals */
  {
    slug: 'how-computers-work',
    title: 'How Computers Work: IT Fundamentals',
    summary: 'Learn what is inside a computer, how software runs on it, and how to talk about it confidently.',
    description:
      'The ideal starting point for any tech career. This course demystifies hardware, operating systems, files, networks and security basics in plain language, with practical activities you can do on your own computer.',
    category: 'it-fundamentals',
    level: 'Beginner',
    access: 'free',
    instructorId: 'tba-it',
    objectives: [
      'Identify the main hardware components and what they do',
      'Explain how an operating system manages programs and files',
      'Describe how computers connect to networks and the internet',
      'Apply basic security and maintenance habits',
    ],
    skills: ['Computer hardware', 'Operating systems', 'File systems', 'Networking basics', 'Digital safety'],
    prerequisites: ['No experience needed: just curiosity'],
    curriculum: [
      m('Inside the machine', 'Hardware in plain language.', [
        l('CPU, memory and storage', 'reading', 10),
        l('Identify the parts of your computer', 'exercise', 12),
        l('Check your understanding', 'quiz', 5),
      ]),
      m('Software and operating systems', 'What makes hardware useful.', [
        l('What an operating system does', 'reading', 10),
        l('Files, folders and file types', 'exercise', 12),
        l('Installing and removing software', 'reading', 8),
      ]),
      m('Connected computers', 'Networks and the internet.', [
        l('How your computer gets online', 'reading', 10),
        l('Browsers and the web', 'reading', 8),
      ]),
      m('Staying safe and healthy', 'Maintenance and security habits.', [
        l('Updates, backups and antivirus', 'exercise', 12),
        l('Project: a personal IT health check', 'project', 25),
      ]),
    ],
  },
  {
    slug: 'operating-systems-essentials',
    title: 'Operating Systems Essentials',
    summary: 'Compare Windows, macOS and Linux and learn how to manage each with confidence.',
    description:
      'Operating systems sit between people and hardware. You will learn how they manage processes, memory, storage and users, and practise common administration tasks across Windows, macOS and Linux.',
    category: 'it-fundamentals',
    level: 'Beginner',
    access: 'free',
    instructorId: 'tba-it',
    objectives: [
      'Explain how an OS manages processes, memory and storage',
      'Perform common tasks on Windows, macOS and Linux',
      'Manage users, permissions and installed software',
      'Use built-in tools to monitor system health',
    ],
    skills: ['Windows', 'macOS', 'Linux', 'User management', 'System monitoring'],
    prerequisites: ['How Computers Work or basic computer confidence'],
    curriculum: [
      m('Under the hood', 'What every OS does.', [
        l('Processes and memory', 'reading', 12),
        l('Storage and file systems', 'reading', 10),
      ]),
      m('Three operating systems', 'Same ideas, different tools.', [
        l('Windows essentials', 'exercise', 18),
        l('macOS essentials', 'exercise', 15),
        l('Linux essentials', 'exercise', 18),
        l('Check your understanding', 'quiz', 6),
      ]),
      m('Administration basics', 'Look after a system.', [
        l('Users and permissions', 'exercise', 15),
        l('Monitoring performance', 'exercise', 15),
      ]),
    ],
  },
  {
    slug: 'it-support-and-troubleshooting',
    title: 'IT Support & Troubleshooting',
    summary: 'Solve everyday technical problems methodically and support users with confidence.',
    description:
      'Practise the skills of a helpful IT support professional: asking the right questions, diagnosing hardware and software faults, documenting tickets and communicating clearly with non-technical users.',
    category: 'it-fundamentals',
    level: 'Beginner',
    access: 'premium',
    instructorId: 'tba-it',
    objectives: [
      'Follow a structured troubleshooting process',
      'Diagnose common hardware, software and connectivity issues',
      'Write clear, useful support tickets',
      'Communicate technical fixes to non-technical users',
    ],
    skills: ['Troubleshooting', 'Help desk', 'Ticketing', 'Customer communication', 'Hardware diagnosis'],
    prerequisites: ['How Computers Work: IT Fundamentals'],
    curriculum: [
      m('The support mindset', 'Problems are people too.', [
        l('What great support looks like', 'reading', 10),
        l('Asking the right questions', 'exercise', 12),
      ]),
      m('Diagnosing problems', 'Hardware, software and connectivity.', [
        l('A repeatable troubleshooting process', 'reading', 12),
        l('Hardware faults', 'exercise', 18),
        l('Software and OS issues', 'exercise', 18),
        l('Connectivity problems', 'exercise', 15),
        l('Check your understanding', 'quiz', 6),
      ]),
      m('Communicating and documenting', 'Close the loop.', [
        l('Writing a good ticket', 'exercise', 12),
        l('Project: a support case study', 'project', 30),
      ]),
    ],
  },

  /* --------------------------------------------------- Courses with lessons */
  ...webDevelopmentCourses,
  ...cybersecurityCourses,
  ...networkingCourses,
  ...cloudCourses,
];

/** Courses merged into another one: old slug -> the course that replaced it, so old links still work. */
export const movedCourses: Record<string, string> = {
  'web-foundations-html-css': 'html-fundamentals',
  'javascript-essentials': 'javascript-fundamentals',
  'cybersecurity-fundamentals': 'introduction-to-cybersecurity',
  'ip-addressing-and-subnetting': 'subnetting-fundamentals',
  'network-troubleshooting': 'network-troubleshooting-fundamentals',
  'cloud-computing-foundations': 'introduction-to-cloud-computing',
};
