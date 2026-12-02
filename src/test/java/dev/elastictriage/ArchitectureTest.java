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

  /** Keeps the risks accepted in .trivyignore out of reach. */
  @ArchTest
  static final ArchRule noXsltViewsOrServerSentEvents =
      noClasses()
          .should()
          .dependOnClassesThat()
          .haveFullyQualifiedName("org.springframework.web.servlet.view.xslt.XsltView")
          .orShould()
          .dependOnClassesThat()
          .haveFullyQualifiedName(
              "org.springframework.web.servlet.mvc.method.annotation.SseEmitter")
          .because("CVE-2026-47884 and CVE-2026-47890 are accepted on the premise they are unused");

  @ArchTest
  static final ArchRule packagesAreFreeOfCycles =
      SlicesRuleDefinition.slices().matching("dev.elastictriage.(*)..").should().beFreeOfCycles();
}
