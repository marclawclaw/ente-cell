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
mixin _$IndexEvent {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IndexEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'IndexEvent()';
}


}

/// @nodoc
class $IndexEventCopyWith<$Res>  {
$IndexEventCopyWith(IndexEvent _, $Res Function(IndexEvent) __);
}


/// Adds pattern-matching-related methods to [IndexEvent].
extension IndexEventPatterns on IndexEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( IndexEvent_Models value)?  models,TResult Function( IndexEvent_Files value)?  files,TResult Function( IndexEvent_Done value)?  done,TResult Function( IndexEvent_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case IndexEvent_Models() when models != null:
return models(_that);case IndexEvent_Files() when files != null:
return files(_that);case IndexEvent_Done() when done != null:
return done(_that);case IndexEvent_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( IndexEvent_Models value)  models,required TResult Function( IndexEvent_Files value)  files,required TResult Function( IndexEvent_Done value)  done,required TResult Function( IndexEvent_Failed value)  failed,}){
final _that = this;
switch (_that) {
case IndexEvent_Models():
return models(_that);case IndexEvent_Files():
return files(_that);case IndexEvent_Done():
return done(_that);case IndexEvent_Failed():
return failed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( IndexEvent_Models value)?  models,TResult? Function( IndexEvent_Files value)?  files,TResult? Function( IndexEvent_Done value)?  done,TResult? Function( IndexEvent_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case IndexEvent_Models() when models != null:
return models(_that);case IndexEvent_Files() when files != null:
return files(_that);case IndexEvent_Done() when done != null:
return done(_that);case IndexEvent_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( BigInt downloaded,  BigInt? total)?  models,TResult Function( int done,  int total)?  files,TResult Function( int processed)?  done,TResult Function( AppError error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case IndexEvent_Models() when models != null:
return models(_that.downloaded,_that.total);case IndexEvent_Files() when files != null:
return files(_that.done,_that.total);case IndexEvent_Done() when done != null:
return done(_that.processed);case IndexEvent_Failed() when failed != null:
return failed(_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( BigInt downloaded,  BigInt? total)  models,required TResult Function( int done,  int total)  files,required TResult Function( int processed)  done,required TResult Function( AppError error)  failed,}) {final _that = this;
switch (_that) {
case IndexEvent_Models():
return models(_that.downloaded,_that.total);case IndexEvent_Files():
return files(_that.done,_that.total);case IndexEvent_Done():
return done(_that.processed);case IndexEvent_Failed():
return failed(_that.error);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( BigInt downloaded,  BigInt? total)?  models,TResult? Function( int done,  int total)?  files,TResult? Function( int processed)?  done,TResult? Function( AppError error)?  failed,}) {final _that = this;
switch (_that) {
case IndexEvent_Models() when models != null:
return models(_that.downloaded,_that.total);case IndexEvent_Files() when files != null:
return files(_that.done,_that.total);case IndexEvent_Done() when done != null:
return done(_that.processed);case IndexEvent_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class IndexEvent_Models extends IndexEvent {
  const IndexEvent_Models({required this.downloaded, this.total}): super._();
  

 final  BigInt downloaded;
 final  BigInt? total;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$IndexEvent_ModelsCopyWith<IndexEvent_Models> get copyWith => _$IndexEvent_ModelsCopyWithImpl<IndexEvent_Models>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IndexEvent_Models&&(identical(other.downloaded, downloaded) || other.downloaded == downloaded)&&(identical(other.total, total) || other.total == total));
}


@override
int get hashCode => Object.hash(runtimeType,downloaded,total);

@override
String toString() {
  return 'IndexEvent.models(downloaded: $downloaded, total: $total)';
}


}

/// @nodoc
abstract mixin class $IndexEvent_ModelsCopyWith<$Res> implements $IndexEventCopyWith<$Res> {
  factory $IndexEvent_ModelsCopyWith(IndexEvent_Models value, $Res Function(IndexEvent_Models) _then) = _$IndexEvent_ModelsCopyWithImpl;
@useResult
$Res call({
 BigInt downloaded, BigInt? total
});




}
/// @nodoc
class _$IndexEvent_ModelsCopyWithImpl<$Res>
    implements $IndexEvent_ModelsCopyWith<$Res> {
  _$IndexEvent_ModelsCopyWithImpl(this._self, this._then);

  final IndexEvent_Models _self;
  final $Res Function(IndexEvent_Models) _then;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? downloaded = null,Object? total = freezed,}) {
  return _then(IndexEvent_Models(
downloaded: null == downloaded ? _self.downloaded : downloaded // ignore: cast_nullable_to_non_nullable
as BigInt,total: freezed == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as BigInt?,
  ));
}


}

/// @nodoc


class IndexEvent_Files extends IndexEvent {
  const IndexEvent_Files({required this.done, required this.total}): super._();
  

 final  int done;
 final  int total;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$IndexEvent_FilesCopyWith<IndexEvent_Files> get copyWith => _$IndexEvent_FilesCopyWithImpl<IndexEvent_Files>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IndexEvent_Files&&(identical(other.done, done) || other.done == done)&&(identical(other.total, total) || other.total == total));
}


@override
int get hashCode => Object.hash(runtimeType,done,total);

@override
String toString() {
  return 'IndexEvent.files(done: $done, total: $total)';
}


}

/// @nodoc
abstract mixin class $IndexEvent_FilesCopyWith<$Res> implements $IndexEventCopyWith<$Res> {
  factory $IndexEvent_FilesCopyWith(IndexEvent_Files value, $Res Function(IndexEvent_Files) _then) = _$IndexEvent_FilesCopyWithImpl;
@useResult
$Res call({
 int done, int total
});




}
/// @nodoc
class _$IndexEvent_FilesCopyWithImpl<$Res>
    implements $IndexEvent_FilesCopyWith<$Res> {
  _$IndexEvent_FilesCopyWithImpl(this._self, this._then);

  final IndexEvent_Files _self;
  final $Res Function(IndexEvent_Files) _then;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? done = null,Object? total = null,}) {
  return _then(IndexEvent_Files(
done: null == done ? _self.done : done // ignore: cast_nullable_to_non_nullable
as int,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class IndexEvent_Done extends IndexEvent {
  const IndexEvent_Done({required this.processed}): super._();
  

 final  int processed;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$IndexEvent_DoneCopyWith<IndexEvent_Done> get copyWith => _$IndexEvent_DoneCopyWithImpl<IndexEvent_Done>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IndexEvent_Done&&(identical(other.processed, processed) || other.processed == processed));
}


@override
int get hashCode => Object.hash(runtimeType,processed);

@override
String toString() {
  return 'IndexEvent.done(processed: $processed)';
}


}

/// @nodoc
abstract mixin class $IndexEvent_DoneCopyWith<$Res> implements $IndexEventCopyWith<$Res> {
  factory $IndexEvent_DoneCopyWith(IndexEvent_Done value, $Res Function(IndexEvent_Done) _then) = _$IndexEvent_DoneCopyWithImpl;
@useResult
$Res call({
 int processed
});




}
/// @nodoc
class _$IndexEvent_DoneCopyWithImpl<$Res>
    implements $IndexEvent_DoneCopyWith<$Res> {
  _$IndexEvent_DoneCopyWithImpl(this._self, this._then);

  final IndexEvent_Done _self;
  final $Res Function(IndexEvent_Done) _then;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? processed = null,}) {
  return _then(IndexEvent_Done(
processed: null == processed ? _self.processed : processed // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class IndexEvent_Failed extends IndexEvent {
  const IndexEvent_Failed({required this.error}): super._();
  

 final  AppError error;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$IndexEvent_FailedCopyWith<IndexEvent_Failed> get copyWith => _$IndexEvent_FailedCopyWithImpl<IndexEvent_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is IndexEvent_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'IndexEvent.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $IndexEvent_FailedCopyWith<$Res> implements $IndexEventCopyWith<$Res> {
  factory $IndexEvent_FailedCopyWith(IndexEvent_Failed value, $Res Function(IndexEvent_Failed) _then) = _$IndexEvent_FailedCopyWithImpl;
@useResult
$Res call({
 AppError error
});




}
/// @nodoc
class _$IndexEvent_FailedCopyWithImpl<$Res>
    implements $IndexEvent_FailedCopyWith<$Res> {
  _$IndexEvent_FailedCopyWithImpl(this._self, this._then);

  final IndexEvent_Failed _self;
  final $Res Function(IndexEvent_Failed) _then;

/// Create a copy of IndexEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(IndexEvent_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as AppError,
  ));
}


}

/// @nodoc
mixin _$SyncEvent {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SyncEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'SyncEvent()';
}


}

/// @nodoc
class $SyncEventCopyWith<$Res>  {
$SyncEventCopyWith(SyncEvent _, $Res Function(SyncEvent) __);
}


/// Adds pattern-matching-related methods to [SyncEvent].
extension SyncEventPatterns on SyncEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( SyncEvent_Progress value)?  progress,TResult Function( SyncEvent_Done value)?  done,TResult Function( SyncEvent_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case SyncEvent_Progress() when progress != null:
return progress(_that);case SyncEvent_Done() when done != null:
return done(_that);case SyncEvent_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( SyncEvent_Progress value)  progress,required TResult Function( SyncEvent_Done value)  done,required TResult Function( SyncEvent_Failed value)  failed,}){
final _that = this;
switch (_that) {
case SyncEvent_Progress():
return progress(_that);case SyncEvent_Done():
return done(_that);case SyncEvent_Failed():
return failed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( SyncEvent_Progress value)?  progress,TResult? Function( SyncEvent_Done value)?  done,TResult? Function( SyncEvent_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case SyncEvent_Progress() when progress != null:
return progress(_that);case SyncEvent_Done() when done != null:
return done(_that);case SyncEvent_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( SyncStage stage,  int done,  int total)?  progress,TResult Function()?  done,TResult Function( AppError error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case SyncEvent_Progress() when progress != null:
return progress(_that.stage,_that.done,_that.total);case SyncEvent_Done() when done != null:
return done();case SyncEvent_Failed() when failed != null:
return failed(_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( SyncStage stage,  int done,  int total)  progress,required TResult Function()  done,required TResult Function( AppError error)  failed,}) {final _that = this;
switch (_that) {
case SyncEvent_Progress():
return progress(_that.stage,_that.done,_that.total);case SyncEvent_Done():
return done();case SyncEvent_Failed():
return failed(_that.error);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( SyncStage stage,  int done,  int total)?  progress,TResult? Function()?  done,TResult? Function( AppError error)?  failed,}) {final _that = this;
switch (_that) {
case SyncEvent_Progress() when progress != null:
return progress(_that.stage,_that.done,_that.total);case SyncEvent_Done() when done != null:
return done();case SyncEvent_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class SyncEvent_Progress extends SyncEvent {
  const SyncEvent_Progress({required this.stage, required this.done, required this.total}): super._();
  

 final  SyncStage stage;
 final  int done;
 final  int total;

/// Create a copy of SyncEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SyncEvent_ProgressCopyWith<SyncEvent_Progress> get copyWith => _$SyncEvent_ProgressCopyWithImpl<SyncEvent_Progress>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SyncEvent_Progress&&(identical(other.stage, stage) || other.stage == stage)&&(identical(other.done, done) || other.done == done)&&(identical(other.total, total) || other.total == total));
}


@override
int get hashCode => Object.hash(runtimeType,stage,done,total);

@override
String toString() {
  return 'SyncEvent.progress(stage: $stage, done: $done, total: $total)';
}


}

/// @nodoc
abstract mixin class $SyncEvent_ProgressCopyWith<$Res> implements $SyncEventCopyWith<$Res> {
  factory $SyncEvent_ProgressCopyWith(SyncEvent_Progress value, $Res Function(SyncEvent_Progress) _then) = _$SyncEvent_ProgressCopyWithImpl;
@useResult
$Res call({
 SyncStage stage, int done, int total
});




}
/// @nodoc
class _$SyncEvent_ProgressCopyWithImpl<$Res>
    implements $SyncEvent_ProgressCopyWith<$Res> {
  _$SyncEvent_ProgressCopyWithImpl(this._self, this._then);

  final SyncEvent_Progress _self;
  final $Res Function(SyncEvent_Progress) _then;

/// Create a copy of SyncEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? stage = null,Object? done = null,Object? total = null,}) {
  return _then(SyncEvent_Progress(
stage: null == stage ? _self.stage : stage // ignore: cast_nullable_to_non_nullable
as SyncStage,done: null == done ? _self.done : done // ignore: cast_nullable_to_non_nullable
as int,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class SyncEvent_Done extends SyncEvent {
  const SyncEvent_Done(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SyncEvent_Done);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'SyncEvent.done()';
}


}




/// @nodoc


class SyncEvent_Failed extends SyncEvent {
  const SyncEvent_Failed({required this.error}): super._();
  

 final  AppError error;

/// Create a copy of SyncEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SyncEvent_FailedCopyWith<SyncEvent_Failed> get copyWith => _$SyncEvent_FailedCopyWithImpl<SyncEvent_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SyncEvent_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'SyncEvent.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $SyncEvent_FailedCopyWith<$Res> implements $SyncEventCopyWith<$Res> {
  factory $SyncEvent_FailedCopyWith(SyncEvent_Failed value, $Res Function(SyncEvent_Failed) _then) = _$SyncEvent_FailedCopyWithImpl;
@useResult
$Res call({
 AppError error
});




}
/// @nodoc
class _$SyncEvent_FailedCopyWithImpl<$Res>
    implements $SyncEvent_FailedCopyWith<$Res> {
  _$SyncEvent_FailedCopyWithImpl(this._self, this._then);

  final SyncEvent_Failed _self;
  final $Res Function(SyncEvent_Failed) _then;

/// Create a copy of SyncEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(SyncEvent_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as AppError,
  ));
}


}

// dart format on
