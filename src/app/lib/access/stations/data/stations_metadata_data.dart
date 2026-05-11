import 'package:json_annotation/json_annotation.dart';

part 'stations_metadata_data.g.dart';

@JsonSerializable(createToJson: false)
final class StationsMetadataData {
  @JsonKey(name: 'generated_at')
  final String generatedAt;

  const StationsMetadataData({required this.generatedAt});

  factory StationsMetadataData.fromJson(Map<String, dynamic> json) =>
      _$StationsMetadataDataFromJson(json);
}
