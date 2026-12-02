package dev.elastictriage;

import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import dev.elastictriage.domain.ClassificationRule;
import dev.elastictriage.domain.Classifier;
import dev.elastictriage.domain.Ruleset;
import dev.elastictriage.domain.Ticket;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.BenchmarkMode;
import org.openjdk.jmh.annotations.Fork;
import org.openjdk.jmh.annotations.Measurement;
import org.openjdk.jmh.annotations.Mode;
import org.openjdk.jmh.annotations.OutputTimeUnit;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.Setup;
import org.openjdk.jmh.annotations.State;
import org.openjdk.jmh.annotations.Warmup;
import org.yaml.snakeyaml.Yaml;

/** Classifies one realistic ticket with the shipped ruleset. */
@State(Scope.Benchmark)
@BenchmarkMode({Mode.Throughput, Mode.AverageTime})
@OutputTimeUnit(TimeUnit.MILLISECONDS)
@Warmup(iterations = 5, time = 1)
@Measurement(iterations = 5, time = 1)
@Fork(2)
public class ClassifierBenchmark {

  private Classifier classifier;
  private Ticket ticket;

  @Setup
  public void setUp() throws IOException {
    classifier = new Classifier(shippedRuleset());
    ticket =
        new Ticket(
            "T-001",
            "Prélèvement en double sur mon abonnement",
            "Bonjour, j'ai été débité deux fois ce mois-ci pour le même abonnement. La page de"
                + " paiement affichait une erreur, j'ai donc recommencé l'opération. Pouvez-vous"
                + " vérifier ma facture et procéder au remboursement ? Merci d'avance.");
  }

  @Benchmark
  public Classification classify() {
    return classifier.classify(ticket);
  }

  private static Ruleset shippedRuleset() throws IOException {
    try (InputStream in = ClassifierBenchmark.class.getResourceAsStream("/application.yml")) {
      Map<String, Map<String, Map<String, Object>>> document = new Yaml().load(in);
      Map<String, Object> rules = document.get("triage").get("rules");
      List<ClassificationRule> compiled = new ArrayList<>();
      @SuppressWarnings("unchecked")
      var categories = (Map<String, List<Map<String, Object>>>) rules.get("categories");
      categories.forEach((category, keywords) ->
          keywords.forEach(keyword ->
              compiled.add(
                  new ClassificationRule(
                      Category.valueOf(category.toUpperCase(Locale.ROOT)),
                      (String) keyword.get("keyword"),
                      (Integer) keyword.get("weight")))));
      return new Ruleset((String) rules.get("version"), compiled);
    }
  }
}
