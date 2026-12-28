// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'account.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$NextStep {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NextStep);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'NextStep()';
}


}

/// @nodoc
class $NextStepCopyWith<$Res>  {
$NextStepCopyWith(NextStep _, $Res Function(NextStep) __);
}


/// Adds pattern-matching-related methods to [NextStep].
extension NextStepPatterns on NextStep {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( NextStep_EmailCode value)?  emailCode,TResult Function( NextStep_Password value)?  password,TResult Function( NextStep_SecondFactor value)?  secondFactor,TResult Function( NextStep_Done value)?  done,required TResult orElse(),}){
final _that = this;
switch (_that) {
case NextStep_EmailCode() when emailCode != null:
return emailCode(_that);case NextStep_Password() when password != null:
return password(_that);case NextStep_SecondFactor() when secondFactor != null:
return secondFactor(_that);case NextStep_Done() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( NextStep_EmailCode value)  emailCode,required TResult Function( NextStep_Password value)  password,required TResult Function( NextStep_SecondFactor value)  secondFactor,required TResult Function( NextStep_Done value)  done,}){
final _that = this;
switch (_that) {
case NextStep_EmailCode():
return emailCode(_that);case NextStep_Password():
return password(_that);case NextStep_SecondFactor():
return secondFactor(_that);case NextStep_Done():
return done(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( NextStep_EmailCode value)?  emailCode,TResult? Function( NextStep_Password value)?  password,TResult? Function( NextStep_SecondFactor value)?  secondFactor,TResult? Function( NextStep_Done value)?  done,}){
final _that = this;
switch (_that) {
case NextStep_EmailCode() when emailCode != null:
return emailCode(_that);case NextStep_Password() when password != null:
return password(_that);case NextStep_SecondFactor() when secondFactor != null:
return secondFactor(_that);case NextStep_Done() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  emailCode,TResult Function()?  password,TResult Function( bool totp,  bool passkey)?  secondFactor,TResult Function( String account)?  done,required TResult orElse(),}) {final _that = this;
switch (_that) {
case NextStep_EmailCode() when emailCode != null:
return emailCode();case NextStep_Password() when password != null:
return password();case NextStep_SecondFactor() when secondFactor != null:
return secondFactor(_that.totp,_that.passkey);case NextStep_Done() when done != null:
return done(_that.account);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  emailCode,required TResult Function()  password,required TResult Function( bool totp,  bool passkey)  secondFactor,required TResult Function( String account)  done,}) {final _that = this;
switch (_that) {
case NextStep_EmailCode():
return emailCode();case NextStep_Password():
return password();case NextStep_SecondFactor():
return secondFactor(_that.totp,_that.passkey);case NextStep_Done():
return done(_that.account);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  emailCode,TResult? Function()?  password,TResult? Function( bool totp,  bool passkey)?  secondFactor,TResult? Function( String account)?  done,}) {final _that = this;
switch (_that) {
case NextStep_EmailCode() when emailCode != null:
return emailCode();case NextStep_Password() when password != null:
return password();case NextStep_SecondFactor() when secondFactor != null:
return secondFactor(_that.totp,_that.passkey);case NextStep_Done() when done != null:
return done(_that.account);case _:
  return null;

}
}

}

/// @nodoc


class NextStep_EmailCode extends NextStep {
  const NextStep_EmailCode(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NextStep_EmailCode);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'NextStep.emailCode()';
}


}




/// @nodoc


class NextStep_Password extends NextStep {
  const NextStep_Password(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NextStep_Password);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'NextStep.password()';
}


}




/// @nodoc


class NextStep_SecondFactor extends NextStep {
  const NextStep_SecondFactor({required this.totp, required this.passkey}): super._();
  

 final  bool totp;
 final  bool passkey;

/// Create a copy of NextStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NextStep_SecondFactorCopyWith<NextStep_SecondFactor> get copyWith => _$NextStep_SecondFactorCopyWithImpl<NextStep_SecondFactor>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NextStep_SecondFactor&&(identical(other.totp, totp) || other.totp == totp)&&(identical(other.passkey, passkey) || other.passkey == passkey));
}


@override
int get hashCode => Object.hash(runtimeType,totp,passkey);

@override
String toString() {
  return 'NextStep.secondFactor(totp: $totp, passkey: $passkey)';
}


}

/// @nodoc
abstract mixin class $NextStep_SecondFactorCopyWith<$Res> implements $NextStepCopyWith<$Res> {
  factory $NextStep_SecondFactorCopyWith(NextStep_SecondFactor value, $Res Function(NextStep_SecondFactor) _then) = _$NextStep_SecondFactorCopyWithImpl;
@useResult
$Res call({
 bool totp, bool passkey
});




}
/// @nodoc
class _$NextStep_SecondFactorCopyWithImpl<$Res>
    implements $NextStep_SecondFactorCopyWith<$Res> {
  _$NextStep_SecondFactorCopyWithImpl(this._self, this._then);

  final NextStep_SecondFactor _self;
  final $Res Function(NextStep_SecondFactor) _then;

/// Create a copy of NextStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? totp = null,Object? passkey = null,}) {
  return _then(NextStep_SecondFactor(
totp: null == totp ? _self.totp : totp // ignore: cast_nullable_to_non_nullable
as bool,passkey: null == passkey ? _self.passkey : passkey // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class NextStep_Done extends NextStep {
  const NextStep_Done({required this.account}): super._();
  

 final  String account;

/// Create a copy of NextStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NextStep_DoneCopyWith<NextStep_Done> get copyWith => _$NextStep_DoneCopyWithImpl<NextStep_Done>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NextStep_Done&&(identical(other.account, account) || other.account == account));
}


@override
int get hashCode => Object.hash(runtimeType,account);

@override
String toString() {
  return 'NextStep.done(account: $account)';
}


}

/// @nodoc
abstract mixin class $NextStep_DoneCopyWith<$Res> implements $NextStepCopyWith<$Res> {
  factory $NextStep_DoneCopyWith(NextStep_Done value, $Res Function(NextStep_Done) _then) = _$NextStep_DoneCopyWithImpl;
@useResult
$Res call({
 String account
});




}
/// @nodoc
class _$NextStep_DoneCopyWithImpl<$Res>
    implements $NextStep_DoneCopyWith<$Res> {
  _$NextStep_DoneCopyWithImpl(this._self, this._then);

  final NextStep_Done _self;
  final $Res Function(NextStep_Done) _then;

/// Create a copy of NextStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? account = null,}) {
  return _then(NextStep_Done(
account: null == account ? _self.account : account // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
