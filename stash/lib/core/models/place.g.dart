// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint

part of 'place.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PlaceModelAdapter extends TypeAdapter<PlaceModel> {
  @override
  final int typeId = 3;

  @override
  PlaceModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PlaceModel(
      id: fields[0] as String,
      name: fields[1] as String,
      category: fields[2] as String,
      city: fields[3] as String,
      address: fields[4] as String,
      latitude: fields[5] as double,
      longitude: fields[6] as double,
      priceLevel: fields[7] as String? ?? '\$',
      rating: fields[8] as double? ?? 4.5,
      imageUrl: fields[9] as String? ?? '',
      linkedResourceIds: (fields[10] as List?)?.cast<String>(),
      isSaved: fields[11] as bool? ?? false,
      isVisited: fields[12] as bool? ?? false,
      notes: fields[13] as String? ?? '',
      fromPost: fields[14] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, PlaceModel obj) {
    writer
      ..writeByte(15)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.category)
      ..writeByte(3)
      ..write(obj.city)
      ..writeByte(4)
      ..write(obj.address)
      ..writeByte(5)
      ..write(obj.latitude)
      ..writeByte(6)
      ..write(obj.longitude)
      ..writeByte(7)
      ..write(obj.priceLevel)
      ..writeByte(8)
      ..write(obj.rating)
      ..writeByte(9)
      ..write(obj.imageUrl)
      ..writeByte(10)
      ..write(obj.linkedResourceIds)
      ..writeByte(11)
      ..write(obj.isSaved)
      ..writeByte(12)
      ..write(obj.isVisited)
      ..writeByte(13)
      ..write(obj.notes)
      ..writeByte(14)
      ..write(obj.fromPost);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaceModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

