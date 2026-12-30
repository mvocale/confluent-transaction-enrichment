package io.example.grounding;

/** Configuration read from environment variables. */
record Config(
    String kafkaBootstrap, String kafkaApiKey, String kafkaApiSecret,
    String requestTopic, String responseTopic, String groupId,
    String gcpProject, String gcpProjectNumber, String dataStoreId,
    String vertexLocation, String geminiModel, int port, int concurrency) {

  static Config fromEnv() {
    return new Config(
        req("KAFKA_BOOTSTRAP"), req("KAFKA_API_KEY"), req("KAFKA_API_SECRET"),
        env("REQUEST_TOPIC", "grounding_request"), env("RESPONSE_TOPIC", "grounding_response"),
        env("GROUP_ID", "grounding-service"),
        req("GCP_PROJECT"), req("GCP_PROJECT_NUMBER"), env("DATA_STORE_ID", "tx-merchants-demo"),
        env("VERTEX_LOCATION", "europe-west8"), env("GEMINI_MODEL", "gemini-2.5-flash"),
        Integer.parseInt(env("PORT", "8080")), Integer.parseInt(env("CONCURRENCY", "8")));
  }

  private static String env(String k, String d) {
    String v = System.getenv(k);
    return v == null || v.isBlank() ? d : v;
  }

  private static String req(String k) {
    String v = System.getenv(k);
    if (v == null || v.isBlank()) throw new IllegalStateException("Missing environment variable " + k);
    return v;
  }
}
