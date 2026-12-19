/// A tiny `Result` type so that failures are *values* rather than exceptions
/// crossing layer boundaries.
///
/// The product requirement is "no crashes": services return a [Result] and the
/// UI decides how to surface a failure.
sealed class Result<T> {
  const Result();

  factory Result.ok(T value) = Ok<T>;
  factory Result.failure(String message, [Object? cause]) = Failure<T>;

  bool get isOk => this is Ok<T>;

  T? get valueOrNull => switch (this) {
        Ok<T>(:final T value) => value,
        Failure<T>() => null,
      };

  R fold<R>({
    required R Function(T value) onOk,
    required R Function(Failure<T> failure) onFailure,
  }) =>
      switch (this) {
        Ok<T>(:final T value) => onOk(value),
        final Failure<T> f => onFailure(f),
      };

  /// Runs [body], converting any thrown object into a [Failure].
  static Future<Result<T>> guard<T>(
    Future<T> Function() body, {
    String context = 'operation',
  }) async {
    try {
      return Result<T>.ok(await body());
    } catch (error) {
      return Result<T>.failure('$context failed: $error', error);
    }
  }
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);
  final T value;
}

final class Failure<T> extends Result<T> {
  const Failure(this.message, [this.cause]);
  final String message;
  final Object? cause;
}
