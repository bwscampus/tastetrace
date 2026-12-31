import { defineRailway, github, postgres, preserve, project, service, volume } from "railway/iac";

export default defineRailway(() => {
  const tastetraceApiDb = postgres("tastetrace-api-db", { region: "us-west2" });
  const postgresVolumeR3Wf = volume("postgres-volume-r3Wf", { alerts: { usage: { "100": {}, "80": {}, "95": {} } }, allowOnlineResize: true, region: "us-west2", sizeMB: 50000 });
  const landing = service("landing", {
    source: github("bwscampus/tastetrace", { checkSuites: true, rootDirectory: "/landing" }),
    replicas: { "us-west2": 1 },
    domains: ["tastetrace.app", "www.tastetrace.app"],
  });
  const tastetraceApi = service("tastetrace-api", {
    source: github("bwscampus/tastetrace", { branch: "main", checkSuites: true, rootDirectory: "/api" }),
    build: { buildEnvironment: "V3", builder: "RAILPACK", watchPatterns: ["/api/**"] },
    healthcheck: "/api/health",
    replicas: { "us-west2": 1 },
    // preserve() means "set in the dashboard, don't clobber from here" — which
    // is what secrets need, and what gives the owner a kill switch on the photo
    // flag without a deploy.
    env: { ALLOWED_HOSTS: preserve(), CHECK_IN_EMAIL_ENABLED: preserve(), OPENAI_API_KEY: preserve(), APP_NAME: preserve(), DATABASE_URL: preserve(), EMAIL_FROM: preserve(), EMAIL_REPLY_TO: preserve(), ENVIRONMENT: preserve(), PASSWORD_RESET_ENABLED: preserve(), PHOTO_RECOGNITION_ENABLED: preserve(), PUBLIC_BASE_URL: preserve(), RESEND_API_KEY: preserve(), SECRET_KEY: preserve(), USDA_API_KEY: preserve(), WELCOME_EMAIL_ENABLED: preserve(), WELCOME_VIDEO_URL: preserve() },
  });

  return project("tastetrace", {
    resources: [landing, tastetraceApiDb, tastetraceApi, postgresVolumeR3Wf],
  });
});
