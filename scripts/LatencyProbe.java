import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Properties;
import org.apache.kafka.clients.consumer.ConsumerConfig;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.serialization.StringDeserializer;

/**
 * End-to-end latency as a consumer sees it: wall clock at reception minus the booking time of the transaction
 * (lat_out values are "transaction_id,booking_ts", see sql/50-latency.sql). Two consumers read the same topic,
 * one with isolation read_committed (what exactly-once readers see) and one with read_uncommitted.
 *
 * Run (Java 21, with the jar of grounding-service on the class path for the Kafka client):
 *   java -cp grounding-service/target/grounding-service.jar scripts/LatencyProbe.java <topic> <seconds>
 * Environment: KAFKA_BOOTSTRAP, KAFKA_API_KEY, KAFKA_API_SECRET.
 */
public class LatencyProbe {
  public static void main(String[] a) throws Exception {
    String topic = a[0];
    long end = System.currentTimeMillis() + Long.parseLong(a[1]) * 1000;
    Thread t1 = new Thread(() -> run(topic, "read_committed", end));
    Thread t2 = new Thread(() -> run(topic, "read_uncommitted", end));
    t1.start(); t2.start(); t1.join(); t2.join();
  }

  static void run(String topic, String isolation, long end) {
    Properties p = new Properties();
    p.put("bootstrap.servers", System.getenv("KAFKA_BOOTSTRAP"));
    p.put("security.protocol", "SASL_SSL");
    p.put("sasl.mechanism", "PLAIN");
    p.put("sasl.jaas.config", "org.apache.kafka.common.security.plain.PlainLoginModule required username=\""
        + System.getenv("KAFKA_API_KEY") + "\" password=\"" + System.getenv("KAFKA_API_SECRET") + "\";");
    p.put(ConsumerConfig.GROUP_ID_CONFIG, "latency-probe-" + isolation + "-" + System.nanoTime());
    p.put(ConsumerConfig.KEY_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class.getName());
    p.put(ConsumerConfig.VALUE_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class.getName());
    p.put(ConsumerConfig.AUTO_OFFSET_RESET_CONFIG, "latest");
    p.put(ConsumerConfig.ISOLATION_LEVEL_CONFIG, isolation);
    List<Double> secs = new ArrayList<>();
    try (KafkaConsumer<String, String> c = new KafkaConsumer<>(p)) {
      c.subscribe(List.of(topic));
      while (System.currentTimeMillis() < end) {
        for (ConsumerRecord<String, String> r : c.poll(Duration.ofMillis(500))) {
          String[] f = r.value().split(",");
          if (f.length < 2) continue;
          try {
            String ts = f[1].trim().replace(' ', 'T');
            if (!ts.endsWith("Z")) ts += "Z";
            double s = (System.currentTimeMillis() - Instant.parse(ts).toEpochMilli()) / 1000.0;
            secs.add(s);
          } catch (Exception ignored) { }
        }
      }
    }
    Collections.sort(secs);
    int n = secs.size();
    if (n == 0) { System.out.printf("%-16s no samples%n", isolation); return; }
    System.out.printf("%-16s n=%d  p50=%.1fs  p90=%.1fs  p99=%.1fs  max=%.1fs%n", isolation, n,
        secs.get(n / 2), secs.get((int) (n * 0.9)), secs.get(Math.min(n - 1, (int) (n * 0.99))), secs.get(n - 1));
  }
}
