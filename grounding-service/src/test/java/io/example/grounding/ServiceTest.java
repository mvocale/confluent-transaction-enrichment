package io.example.grounding;

import static org.junit.jupiter.api.Assertions.*;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import org.junit.jupiter.api.Test;

class ServiceTest {
  private static final ObjectMapper JSON = new ObjectMapper();

  @Test
  void parsesPlainJson() throws Exception {
    var r = GoogleClient.parseGemini("{\"merchant\": \"ESSELUNGA\", \"categoria\": \"supermercato\", \"citta\": \"MILANO\"}");
    assertEquals("ESSELUNGA", r.get("merchant").asText());
    assertEquals("supermercato", r.get("category").asText());
    assertEquals("MILANO", r.get("city").asText());
  }

  @Test
  void parsesJsonInsideCodeFence() throws Exception {
    var r = GoogleClient.parseGemini("```json\n{\"merchant\": \"ENI\", \"categoria\": \"carburante\", \"citta\": \"ROMA\"}\n```");
    assertEquals("ENI", r.get("merchant").asText());
  }

  @Test
  void rejectsAnswersThatAreNotValidMerchantJson() {
    for (String bad : new String[] {"", "non so", "{\"merchant\": \"\"}", "{merchant: ESSELUNGA}"}) {
      IOException e = assertThrows(IOException.class, () -> GoogleClient.parseGemini(bad), bad);
      assertTrue(e.getMessage().startsWith("AI_INVALID_JSON"), e.getMessage());
    }
  }

  @Test
  void invalidRequestsBecomeErrorAnswersAndKeepTheId() throws Exception {
    JsonNode unknown = JSON.readTree(App.handle("{\"id\":\"r1\",\"type\":\"boh\",\"query\":\"x\"}", null));
    assertEquals("ERROR", unknown.get("status").asText());
    assertEquals("r1", unknown.get("id").asText());

    JsonNode noQuery = JSON.readTree(App.handle("{\"id\":\"r2\",\"type\":\"places\"}", null));
    assertEquals("ERROR", noQuery.get("status").asText());
    assertEquals("r2", noQuery.get("id").asText());

    JsonNode garbage = JSON.readTree(App.handle("non e' json", null));
    assertEquals("ERROR", garbage.get("status").asText());
    assertEquals("unknown", garbage.get("id").asText());
  }

  @Test
  void batchRunsInParallelAndKeepsTheOrder() throws Exception {
    var pool = java.util.concurrent.Executors.newFixedThreadPool(8);
    try {
      var values = java.util.List.of("a", "b", "c", "d", "e", "f", "g", "h");
      long t0 = System.nanoTime();
      var answers = App.processBatch(values, v -> {
        try {
          Thread.sleep(300);
        } catch (InterruptedException e) {
          throw new RuntimeException(e);
        }
        return v.toUpperCase();
      }, pool);
      long ms = (System.nanoTime() - t0) / 1_000_000;
      assertEquals(java.util.List.of("A", "B", "C", "D", "E", "F", "G", "H"), answers);
      assertTrue(ms < 1_200, "expected parallel execution, took " + ms + " ms");
    } finally {
      pool.shutdown();
    }
  }

  @Test
  void aFailingHandlerDoesNotLoseTheBatch() throws Exception {
    var pool = java.util.concurrent.Executors.newFixedThreadPool(2);
    try {
      var answers = App.processBatch(java.util.List.of("ok", "boom"), v -> {
        if (v.equals("boom")) throw new IllegalStateException("x");
        return v;
      }, pool);
      assertEquals("ok", answers.get(0));
      assertTrue(answers.get(1).contains("ERROR"));
    } finally {
      pool.shutdown();
    }
  }

  @Test
  void logReasonNeverCarriesTheText() {
    assertEquals("IOException HTTP 403", App.reason(new IOException("HTTP 403: {\"msg\":\"causale con dati\"}")));
    assertEquals("IOException AI_INVALID_JSON", App.reason(new IOException("AI_INVALID_JSON: PAGAMENTO MARIO ROSSI")));
    assertEquals("IllegalArgumentException", App.reason(new IllegalArgumentException("unknown type: x")));
  }
}
