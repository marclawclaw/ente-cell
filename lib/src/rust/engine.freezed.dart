// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'engine.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Target {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Target);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'Target()';
}


}

/// @nodoc
class $TargetCopyWith<$Res>  {
$TargetCopyWith(Target _, $Res Function(Target) __);
}


/// Adds pattern-matching-related methods to [Target].
extension TargetPatterns on Target {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( Target_NewPerson value)?  newPerson,TResult Function( Target_ExistingPerson value)?  existingPerson,TResult Function( Target_Ignore value)?  ignore,required TResult orElse(),}){
final _that = this;
switch (_that) {
case Target_NewPerson() when newPerson != null:
return newPerson(_that);case Target_ExistingPerson() when existingPerson != null:
return existingPerson(_that);case Target_Ignore() when ignore != null:
return ignore(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( Target_NewPerson value)  newPerson,required TResult Function( Target_ExistingPerson value)  existingPerson,required TResult Function( Target_Ignore value)  ignore,}){
final _that = this;
switch (_that) {
case Target_NewPerson():
return newPerson(_that);case Target_ExistingPerson():
return existingPerson(_that);case Target_Ignore():
return ignore(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( Target_NewPerson value)?  newPerson,TResult? Function( Target_ExistingPerson value)?  existingPerson,TResult? Function( Target_Ignore value)?  ignore,}){
final _that = this;
switch (_that) {
case Target_NewPerson() when newPerson != null:
return newPerson(_that);case Target_ExistingPerson() when existingPerson != null:
return existingPerson(_that);case Target_Ignore() when ignore != null:
return ignore(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String name)?  newPerson,TResult Function( String id)?  existingPerson,TResult Function()?  ignore,required TResult orElse(),}) {final _that = this;
switch (_that) {
case Target_NewPerson() when newPerson != null:
return newPerson(_that.name);case Target_ExistingPerson() when existingPerson != null:
return existingPerson(_that.id);case Target_Ignore() when ignore != null:
return ignore();case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String name)  newPerson,required TResult Function( String id)  existingPerson,required TResult Function()  ignore,}) {final _that = this;
switch (_that) {
case Target_NewPerson():
return newPerson(_that.name);case Target_ExistingPerson():
return existingPerson(_that.id);case Target_Ignore():
return ignore();}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String name)?  newPerson,TResult? Function( String id)?  existingPerson,TResult? Function()?  ignore,}) {final _that = this;
switch (_that) {
case Target_NewPerson() when newPerson != null:
return newPerson(_that.name);case Target_ExistingPerson() when existingPerson != null:
return existingPerson(_that.id);case Target_Ignore() when ignore != null:
return ignore();case _:
  return null;

}
}

}

/// @nodoc


class Target_NewPerson extends Target {
  const Target_NewPerson({required this.name}): super._();
  

 final  String name;

/// Create a copy of Target
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$Target_NewPersonCopyWith<Target_NewPerson> get copyWith => _$Target_NewPersonCopyWithImpl<Target_NewPerson>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Target_NewPerson&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode => Object.hash(runtimeType,name);

@override
String toString() {
  return 'Target.newPerson(name: $name)';
}


}

/// @nodoc
abstract mixin class $Target_NewPersonCopyWith<$Res> implements $TargetCopyWith<$Res> {
  factory $Target_NewPersonCopyWith(Target_NewPerson value, $Res Function(Target_NewPerson) _then) = _$Target_NewPersonCopyWithImpl;
@useResult
$Res call({
 String name
});




}
/// @nodoc
class _$Target_NewPersonCopyWithImpl<$Res>
    implements $Target_NewPersonCopyWith<$Res> {
  _$Target_NewPersonCopyWithImpl(this._self, this._then);

  final Target_NewPerson _self;
  final $Res Function(Target_NewPerson) _then;

/// Create a copy of Target
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,}) {
  return _then(Target_NewPerson(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class Target_ExistingPerson extends Target {
  const Target_ExistingPerson({required this.id}): super._();
  

 final  String id;

/// Create a copy of Target
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$Target_ExistingPersonCopyWith<Target_ExistingPerson> get copyWith => _$Target_ExistingPersonCopyWithImpl<Target_ExistingPerson>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Target_ExistingPerson&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode => Object.hash(runtimeType,id);

@override
String toString() {
  return 'Target.existingPerson(id: $id)';
}


}

/// @nodoc
abstract mixin class $Target_ExistingPersonCopyWith<$Res> implements $TargetCopyWith<$Res> {
  factory $Target_ExistingPersonCopyWith(Target_ExistingPerson value, $Res Function(Target_ExistingPerson) _then) = _$Target_ExistingPersonCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$Target_ExistingPersonCopyWithImpl<$Res>
    implements $Target_ExistingPersonCopyWith<$Res> {
  _$Target_ExistingPersonCopyWithImpl(this._self, this._then);

  final Target_ExistingPerson _self;
  final $Res Function(Target_ExistingPerson) _then;

/// Create a copy of Target
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(Target_ExistingPerson(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class Target_Ignore extends Target {
  const Target_Ignore(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Target_Ignore);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'Target.ignore()';
}


}




// dart format on
