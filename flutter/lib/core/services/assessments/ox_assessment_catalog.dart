import 'ox_assessment_models.dart';
import 'ox_ipip_ipc.dart';
import 'ox_ipip_neo_120.dart';

export 'ox_assessment_models.dart';

abstract final class OxAssessmentCatalog {
  static const definitions = <OxAssessmentDefinition>[oxIpipNeo120, oxIpipIpc];

  static OxAssessmentDefinition? find(String id) {
    for (final definition in definitions) {
      if (definition.id == id) return definition;
    }
    return null;
  }
}
