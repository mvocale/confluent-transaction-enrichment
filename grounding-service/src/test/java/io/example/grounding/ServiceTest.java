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
}
