package dev.elastictriage.adapter.out.rules;

import dev.elastictriage.domain.Category;
import jakarta.validation.Valid;
import jakarta.validation.constraints.AssertTrue;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import java.util.List;
import java.util.Map;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;
import org.springframework.validation.annotation.Validated;

/** Service configuration, validated at startup. */
@Validated
@ConfigurationProperties("triage")
public record TriageProperties(@Valid @NotNull Rules rules, @Valid @DefaultValue CpuCost cpuCost) {

  public record Rules(
      @NotBlank String version,
      @NotEmpty Map<Category, @NotEmpty List<@Valid Keyword>> categories) {

    @AssertTrue(message = "SECURITY, BILLING and TECHNICAL need keywords, and OTHER takes none")
    public boolean isEveryCategoryCovered() {
      return categories == null
          || (categories.containsKey(Category.SECURITY)
              && categories.containsKey(Category.BILLING)
              && categories.containsKey(Category.TECHNICAL)
              && !categories.containsKey(Category.OTHER));
    }
  }

  public record Keyword(@NotBlank String keyword, @Min(1) int weight) {}

  public record CpuCost(@Min(0) @DefaultValue("0") int iterations) {}
}
