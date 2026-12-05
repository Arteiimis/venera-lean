class Res<T> {
  final String? errorMessage;

  final T? _data;

  bool get error => errorMessage != null;

  bool get success => !error;

  T get data => _data ?? (throw Exception(errorMessage));

  T? get dataOrNull => _data;

  final dynamic subData;

  @override
  String toString() => _data.toString();

  Res.fromErrorRes(Res another, {this.subData})
      : _data = null,
        errorMessage = another.errorMessage;

  const Res(this._data, {this.errorMessage, this.subData});

  const Res.error(String err)
      : _data = null,
        subData = null,
        errorMessage = err;
}
