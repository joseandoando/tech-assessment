import { SecretManagerServiceClient } from "@google-cloud/secret-manager";

export interface SecretsClient {
  accessSecret(secretId: string, version?: string): Promise<string>;
}

export class MissingSecretError extends Error {
  constructor(readonly secretId: string) {
    super(`Required secret is missing or empty: ${secretId}`);
    this.name = "MissingSecretError";
  }
}

export function createSecretsClient(
  projectId = process.env.GCP_PROJECT_ID ?? "floci-local",
): SecretsClient {
  const emulatorHost = process.env.SECRET_MANAGER_EMULATOR_HOST;

  if (emulatorHost) {
    return {
      async accessSecret(secretId: string, version = "latest"): Promise<string> {
        const url =
          `http://${emulatorHost}/v1/projects/${projectId}` +
          `/secrets/${secretId}/versions/${version}:access`;

        const response = await fetch(url);

        if (!response.ok) {
          throw new MissingSecretError(secretId);
        }

        const body = (await response.json()) as {
          payload?: { data?: string };
        };

        const encoded = body.payload?.data;

        if (!encoded) {
          throw new MissingSecretError(secretId);
        }

        return Buffer.from(encoded, "base64").toString("utf8");
      },
    };
  }

  const client = new SecretManagerServiceClient();

  return {
    async accessSecret(secretId: string, version = "latest"): Promise<string> {
      const name =
        `projects/${projectId}/secrets/${secretId}/versions/${version}`;

      const [response] = await client.accessSecretVersion({ name });
      const value = response.payload?.data?.toString();

      if (!value) {
        throw new MissingSecretError(secretId);
      }

      return value;
    },
  };
}

export function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }

  let mismatch = 0;

  for (let i = 0; i < a.length; i += 1) {
    mismatch |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }

  return mismatch === 0;
}
