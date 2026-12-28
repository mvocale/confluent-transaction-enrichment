package io.example.grounding;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.google.auth.oauth2.GoogleCredentials;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.List;

/**
 * Calls Places API (New) and Vertex AI Search with the credentials of the Cloud Run service account
 * (Application Default Credentials: tokens are refreshed by the library, nothing to rotate by hand).
 */
class GoogleClient {
  private static final ObjectMapper JSON = new ObjectMapper();
  private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();
  private final GoogleCredentials credentials;
  private final Config cfg;

  GoogleClient(Config cfg) throws IOException {
    this.cfg = cfg;
    this.credentials = GoogleCredentials.getApplicationDefault()
        .createScoped(List.of("https://www.googleapis.com/auth/cloud-platform"));
  }

  /** Text search on Places. Returns name, address and types of the best match. */
  ObjectNode places(String query) throws IOException, InterruptedException {
    ObjectNode body = JSON.createObjectNode().put("textQuery", query).put("maxResultCount", 3);
    HttpRequest.Builder rb = base("https://places.googleapis.com/v1/places:searchText", body)
        .header("X-Goog-FieldMask", "places.displayName,places.formattedAddress,places.types");
    JsonNode res = send(rb);
    ObjectNode out = JSON.createObjectNode();
    JsonNode first = res.path("places").path(0);
    out.put("hits", res.path("places").size());
    if (!first.isMissingNode()) {
      out.put("name", first.path("displayName").path("text").asText(null));
      out.put("address", first.path("formattedAddress").asText(null));
      out.put("types", first.path("types").toString());
    }
    return out;
  }

  /** Query on the merchant data store. Returns merchant, category and MCC of the best match. */
  ObjectNode search(String query) throws IOException, InterruptedException {
    String url = "https://discoveryengine.googleapis.com/v1/projects/" + cfg.gcpProjectNumber()
        + "/locations/global/collections/default_collection/dataStores/" + cfg.dataStoreId()
        + "/servingConfigs/default_search:search";
    ObjectNode body = JSON.createObjectNode().put("query", query).put("pageSize", 3);
    JsonNode res = send(base(url, body));
    ObjectNode out = JSON.createObjectNode();
    JsonNode first = res.path("results").path(0).path("document").path("structData");
    out.put("hits", res.path("results").size());
    if (!first.isMissingNode()) {
      out.put("merchant", first.path("merchant").asText(null));
      out.put("category", first.path("categoria").asText(null));
      out.put("mcc", first.path("mcc").asText(null));
    }
    return out;
  }

  private HttpRequest.Builder base(String url, JsonNode body) throws IOException {
    credentials.refreshIfExpired();
    return HttpRequest.newBuilder(URI.create(url))
        .timeout(Duration.ofSeconds(15))
        .header("Authorization", "Bearer " + credentials.getAccessToken().getTokenValue())
        .header("X-Goog-User-Project", cfg.gcpProject())
        .header("Content-Type", "application/json")
        .POST(HttpRequest.BodyPublishers.ofString(body.toString()));
  }

  /** Sends the request, retrying 429 and 5xx with exponential backoff. */
  private JsonNode send(HttpRequest.Builder rb) throws IOException, InterruptedException {
    HttpRequest req = rb.build();
    long wait = 500;
    for (int attempt = 1; ; attempt++) {
      HttpResponse<String> r = http.send(req, HttpResponse.BodyHandlers.ofString());
      int s = r.statusCode();
      if (s == 200) return JSON.readTree(r.body());
      boolean retry = s == 429 || s >= 500;
      if (!retry || attempt == 4) throw new IOException("HTTP " + s + ": " + abbreviate(r.body()));
      Thread.sleep(wait);
      wait *= 2;
    }
  }

  static String abbreviate(String s) {
    return s == null ? "" : s.length() > 300 ? s.substring(0, 300) : s;
  }
}
