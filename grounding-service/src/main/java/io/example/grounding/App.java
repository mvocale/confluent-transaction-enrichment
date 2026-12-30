package io.example.grounding;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.function.Function;
import org.apache.kafka.clients.consumer.ConsumerConfig;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.ProducerConfig;
import org.apache.kafka.clients.producer.ProducerRecord;
import org.apache.kafka.common.errors.WakeupException;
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

    ExecutorService pool = Executors.newFixedThreadPool(cfg.concurrency());
    try (KafkaConsumer<String, String> consumer = new KafkaConsumer<>(consumerProps(cfg));
         KafkaProducer<String, String> producer = new KafkaProducer<>(producerProps(cfg))) {
      // SIGTERM (Cloud Run revision change, scale in): finish the batch in flight, commit, then leave the group.
      Thread main = Thread.currentThread();
      Runtime.getRuntime().addShutdownHook(new Thread(() -> {
        consumer.wakeup();
        try {
          main.join(8_000);
        } catch (InterruptedException ignored) {
          Thread.currentThread().interrupt();
        }
      }));
      consumer.subscribe(List.of(cfg.requestTopic()));
      LOG.info("Consuming {} and answering on {} with {} workers", cfg.requestTopic(), cfg.responseTopic(), cfg.concurrency());
      try {
        while (true) {
          var records = consumer.poll(Duration.ofSeconds(1));
          if (records.isEmpty()) continue;
          List<String> values = new ArrayList<>();
          for (ConsumerRecord<String, String> rec : records) values.add(rec.value());
          List<String> answers = processBatch(values, v -> handle(v, google), pool);
          for (int i = 0; i < values.size(); i++) {
            producer.send(new ProducerRecord<>(cfg.responseTopic(), idOf(values.get(i)), answers.get(i)));
          }
          producer.flush();       // answers are durable before the offsets are committed
          consumer.commitSync();  // at-least-once: a replayed request produces the same answer
        }
      } catch (WakeupException e) {
        LOG.info("Shutting down");
      }
    } finally {
      pool.shutdown();
      health.stop(0);
    }
  }

  /** Runs the handler on every request in parallel and returns the answers in the order of the requests. */
  static List<String> processBatch(List<String> values, Function<String, String> handler, ExecutorService pool)
      throws InterruptedException {
    List<Future<String>> futures = new ArrayList<>();
    for (String v : values) futures.add(pool.submit(() -> handler.apply(v)));
    List<String> answers = new ArrayList<>();
    for (Future<String> f : futures) {
      try {
        answers.add(f.get(5, TimeUnit.MINUTES));
      } catch (ExecutionException | java.util.concurrent.TimeoutException e) {
        answers.add("{\"status\":\"ERROR\",\"error\":\"" + e.getClass().getSimpleName() + "\"}");
      }
    }
    return answers;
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
      LOG.warn("request failed: id={} type={} cause={}", out.path("id").asText("?"), out.path("type").asText("?"), reason(e));
      out.put("status", "ERROR").put("error", GoogleClient.abbreviate(e.toString()));
      if (!out.has("id")) out.put("id", idOf(value));
    }
    return out.toString();
  }

  /** Exception class and, for HTTP errors, the status: never the text of the request or of the model answer. */
  static String reason(Exception e) {
    String m = e.getMessage() == null ? "" : e.getMessage();
    var x = java.util.regex.Pattern.compile("^(HTTP \\d+|AI_INVALID_JSON)").matcher(m);
    return e.getClass().getSimpleName() + (x.find() ? " " + x.group(1) : "");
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
    p.put(ConsumerConfig.MAX_POLL_INTERVAL_MS_CONFIG, "600000");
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
