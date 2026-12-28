package io.example.grounding;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Properties;
import org.apache.kafka.clients.consumer.ConsumerConfig;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.ProducerConfig;
import org.apache.kafka.clients.producer.ProducerRecord;
import org.apache.kafka.common.serialization.StringDeserializer;
import org.apache.kafka.common.serialization.StringSerializer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Reads grounding requests from Kafka, calls Places / Vertex AI Search from inside the Google Cloud
 * perimeter and writes the answers to another topic.
 *
 * <p>Request : {"id":"r1","type":"places|search|gemini","query":"..."}
 * <p>Response: {"id":"r1","type":"...","status":"OK|ERROR","error":"...", ...fields of the result}
 */
public class App {
  private static final Logger LOG = LoggerFactory.getLogger(App.class);
  private static final ObjectMapper JSON = new ObjectMapper();

  public static void main(String[] args) throws Exception {
    Config cfg = Config.fromEnv();
    GoogleClient google = new GoogleClient(cfg);

    // Cloud Run needs a listening port; it is also the liveness endpoint.
    HttpServer health = HttpServer.create(new InetSocketAddress(cfg.port()), 0);
    health.createContext("/", ex -> {
      byte[] b = "ok".getBytes(StandardCharsets.UTF_8);
      ex.sendResponseHeaders(200, b.length);
      ex.getResponseBody().write(b);
      ex.close();
    });
    health.start();

    try (KafkaConsumer<String, String> consumer = new KafkaConsumer<>(consumerProps(cfg));
         KafkaProducer<String, String> producer = new KafkaProducer<>(producerProps(cfg))) {
      consumer.subscribe(List.of(cfg.requestTopic()));
      LOG.info("Consuming {} and answering on {}", cfg.requestTopic(), cfg.responseTopic());
      while (true) {
        var records = consumer.poll(Duration.ofSeconds(1));
        for (ConsumerRecord<String, String> rec : records) {
          String answer = handle(rec.value(), google);
          String id = idOf(rec.value());
          producer.send(new ProducerRecord<>(cfg.responseTopic(), id, answer));
        }
        if (!records.isEmpty()) {
          producer.flush();       // answers are durable before the offsets are committed
          consumer.commitSync();  // at-least-once: a replayed request produces the same answer
        }
      }
    }
  }

  static String handle(String value, GoogleClient google) {
    ObjectNode out = JSON.createObjectNode();
    try {
      JsonNode req = JSON.readTree(value);
      String id = req.path("id").asText();
      String type = req.path("type").asText();
      String query = req.path("query").asText();
      out.put("id", id).put("type", type);
      if (id.isEmpty() || query.isEmpty()) throw new IllegalArgumentException("id and query are required");
      ObjectNode result = switch (type) {
        case "places" -> google.places(query);
        case "search" -> google.search(query);
        case "gemini" -> google.gemini(query);
        default -> throw new IllegalArgumentException("unknown type: " + type);
      };
      out.put("status", "OK");
      out.setAll(result);
    } catch (Exception e) {
      LOG.warn("request failed: {}", e.toString());
      out.put("status", "ERROR").put("error", GoogleClient.abbreviate(e.toString()));
      if (!out.has("id")) out.put("id", idOf(value));
    }
    return out.toString();
  }

  private static String idOf(String value) {
    try {
      return JSON.readTree(value).path("id").asText("unknown");
    } catch (Exception e) {
      return "unknown";
    }
  }

  private static Properties common(Config cfg) {
    Properties p = new Properties();
    p.put("bootstrap.servers", cfg.kafkaBootstrap());
    p.put("security.protocol", "SASL_SSL");
    p.put("sasl.mechanism", "PLAIN");
    p.put("sasl.jaas.config", "org.apache.kafka.common.security.plain.PlainLoginModule required username=\""
        + cfg.kafkaApiKey() + "\" password=\"" + cfg.kafkaApiSecret() + "\";");
    p.put("client.dns.lookup", "use_all_dns_ips");
    return p;
  }

  private static Properties consumerProps(Config cfg) {
    Properties p = common(cfg);
    p.put(ConsumerConfig.GROUP_ID_CONFIG, cfg.groupId());
    p.put(ConsumerConfig.KEY_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class.getName());
    p.put(ConsumerConfig.VALUE_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class.getName());
    p.put(ConsumerConfig.ENABLE_AUTO_COMMIT_CONFIG, "false");
    p.put(ConsumerConfig.AUTO_OFFSET_RESET_CONFIG, "earliest");
    p.put(ConsumerConfig.MAX_POLL_RECORDS_CONFIG, "20");
    return p;
  }

  private static Properties producerProps(Config cfg) {
    Properties p = common(cfg);
    p.put(ProducerConfig.KEY_SERIALIZER_CLASS_CONFIG, StringSerializer.class.getName());
    p.put(ProducerConfig.VALUE_SERIALIZER_CLASS_CONFIG, StringSerializer.class.getName());
    p.put(ProducerConfig.ACKS_CONFIG, "all");
    p.put(ProducerConfig.ENABLE_IDEMPOTENCE_CONFIG, "true");
    return p;
  }
}
