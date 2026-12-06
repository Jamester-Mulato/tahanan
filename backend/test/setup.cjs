// Test-only environment. No real credentials belong here.
process.env.NODE_ENV = "test";
process.env.GOOGLE_CLIENT_IDS =
  "test-client-id.apps.googleusercontent.com";
process.env.JWT_SECRET =
  "test-only-jwt-secret-that-is-longer-than-32-characters";
