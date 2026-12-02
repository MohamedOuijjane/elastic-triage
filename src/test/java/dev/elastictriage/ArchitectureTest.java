package dev.elastictriage;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.classes;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;
import com.tngtech.archunit.library.dependencies.SlicesRuleDefinition;
import org.junit.jupiter.api.Tag;

/** Runs on the JVM only: not supported in a native test image. */
@Tag("jvm-only")
@AnalyzeClasses(
    packages = "dev.elastictriage",
    importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

  @ArchTest
  static final ArchRule domainDependsOnlyOnTheJdk =
      classes()
          .that()
          .resideInAPackage("dev.elastictriage.domain..")
          .should()
          .onlyDependOnClassesThat()
          .resideInAnyPackage("dev.elastictriage.domain..", "java..");

  @ArchTest
  static final ArchRule applicationDependsOnlyOnTheDomain =
      classes()
          .that()
          .resideInAPackage("dev.elastictriage.application..")
          .should()
          .onlyDependOnClassesThat()
          .resideInAnyPackage(
              "dev.elastictriage.application..", "dev.elastictriage.domain..", "java..");

  @ArchTest
  static final ArchRule inboundAdaptersDoNotUseOutboundAdapters =
      noClasses()
          .that()
          .resideInAPackage("..adapter.in..")
          .should()
          .dependOnClassesThat()
          .resideInAPackage("..adapter.out..");

  @ArchTest
  static final ArchRule outboundAdaptersDoNotUseInboundAdapters =
      noClasses()
          .that()
          .resideInAPackage("..adapter.out..")
          .should()
          .dependOnClassesThat()
          .resideInAPackage("..adapter.in..");

  @ArchTest
  static final ArchRule packagesAreFreeOfCycles =
      SlicesRuleDefinition.slices().matching("dev.elastictriage.(*)..").should().beFreeOfCycles();
}
