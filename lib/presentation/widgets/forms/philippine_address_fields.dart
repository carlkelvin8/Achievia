import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class PhilippineAddressFields extends StatefulWidget {
  const PhilippineAddressFields({
    super.key,
    required this.controller,
    this.validator,
  });
  final TextEditingController controller;
  final FormFieldValidator<String>? validator;

  @override
  State<PhilippineAddressFields> createState() =>
      _PhilippineAddressFieldsState();
}

class _PsgcPlace {
  const _PsgcPlace(this.name, this.code);
  final String name;
  final String code;
  factory _PsgcPlace.fromJson(Map<String, dynamic> json) =>
      _PsgcPlace(json['name'] as String, json['code'] as String);
}

class _PhilippineAddressFieldsState extends State<PhilippineAddressFields> {
  static const _base = 'https://psgc.gitlab.io/api';
  final _province = TextEditingController();
  final _city = TextEditingController();
  final _barangay = TextEditingController();
  List<_PsgcPlace> _provinces = [];
  List<_PsgcPlace> _cities = [];
  List<_PsgcPlace> _barangays = [];
  String? _provinceCode;
  String? _cityCode;
  bool _loadingProvinces = true;
  bool _loadingCities = false;
  bool _loadingBarangays = false;
  String? _error;
  final Map<String, int> _loadGenerations = {};
  TextEditingController? _cityInput;
  TextEditingController? _barangayInput;

  @override
  void initState() {
    super.initState();
    _load('/provinces/', (items) {
      _provinces = items;
    }, requestKey: 'provinces');
  }

  Future<void> _load(
    String url,
    void Function(List<_PsgcPlace>) save, {
    required String requestKey,
  }) async {
    final generation = (_loadGenerations[requestKey] ?? 0) + 1;
    _loadGenerations[requestKey] = generation;
    setState(() {
      _error = null;
      switch (requestKey) {
        case 'provinces':
          _loadingProvinces = true;
        case 'cities':
          _loadingCities = true;
        case 'barangays':
          _loadingBarangays = true;
      }
    });
    try {
      final response = await http
          .get(Uri.parse('$_base$url'))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('Location service unavailable');
      }
      final data = jsonDecode(response.body) as List<dynamic>;
      final items = data
          .map((row) => _PsgcPlace.fromJson(row as Map<String, dynamic>))
          .toList();
      if (!mounted || _loadGenerations[requestKey] != generation) return;
      setState(() {
        save(items);
        switch (requestKey) {
          case 'provinces':
            _loadingProvinces = false;
          case 'cities':
            _loadingCities = false;
          case 'barangays':
            _loadingBarangays = false;
        }
      });
    } catch (_) {
      if (!mounted || _loadGenerations[requestKey] != generation) return;
      setState(() {
        switch (requestKey) {
          case 'provinces':
            _loadingProvinces = false;
          case 'cities':
            _loadingCities = false;
          case 'barangays':
            _loadingBarangays = false;
        }
        _error =
            'Could not load Philippine locations. Check your connection and retry.';
      });
    }
  }

  void _syncAddress() {
    widget.controller.text = [
      _barangay.text,
      _city.text,
      _province.text,
    ].where((part) => part.trim().isNotEmpty).join(', ');
  }

  void _invalidateLoads(String requestKey) {
    _loadGenerations[requestKey] = (_loadGenerations[requestKey] ?? 0) + 1;
    switch (requestKey) {
      case 'provinces':
        _loadingProvinces = false;
      case 'cities':
        _loadingCities = false;
      case 'barangays':
        _loadingBarangays = false;
    }
  }

  Future<void> _selectProvince(_PsgcPlace value) async {
    _province.text = value.name;
    _provinceCode = value.code;
    _city.clear();
    _barangay.clear();
    _cityCode = null;
    _cities = [];
    _barangays = [];
    _invalidateLoads('barangays');
    _syncAddress();
    setState(() => _loadingCities = true);
    await _load('/provinces/${value.code}/cities-municipalities/', (items) {
      _cities = items;
    }, requestKey: 'cities');
  }

  Future<void> _selectCity(_PsgcPlace value) async {
    _city.text = value.name;
    _cityCode = value.code;
    _barangay.clear();
    _barangays = [];
    _invalidateLoads('barangays');
    _syncAddress();
    setState(() => _loadingBarangays = true);
    await _load('/cities-municipalities/${value.code}/barangays/', (items) {
      _barangays = items;
    }, requestKey: 'barangays');
  }

  Widget _field(
    String label,
    TextEditingController controller,
    List<_PsgcPlace> places, {
    bool enabled = true,
    bool loading = false,
    required ValueChanged<_PsgcPlace> onSelected,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Autocomplete<_PsgcPlace>(
        displayStringForOption: (place) => place.name,
        optionsBuilder: (value) {
          final query = value.text.trim().toLowerCase();
          if (query.length < 2) return const Iterable<_PsgcPlace>.empty();
          return places
              .where((place) => place.name.toLowerCase().contains(query))
              .take(12);
        },
        onSelected: onSelected,
        fieldViewBuilder: (context, textController, focusNode, onSubmitted) {
          switch (label) {
            case 'City/Municipality':
              _cityInput = textController;
            case 'Barangay':
              _barangayInput = textController;
          }
          if (controller.text.isNotEmpty &&
              textController.text != controller.text) {
            textController.text = controller.text;
          }
          return TextFormField(
            controller: textController,
            focusNode: focusNode,
            enabled: enabled,
            style: const TextStyle(color: Color(0xFF1F2937)),
            validator: (value) {
              if (controller.text.trim().isEmpty) return '$label is required';
              final selected = switch (label) {
                'Province' =>
                  _provinceCode != null &&
                      _provinces.any(
                        (p) =>
                            p.code == _provinceCode &&
                            p.name == controller.text,
                      ),
                'City/Municipality' =>
                  _cityCode != null &&
                      _cities.any(
                        (p) => p.code == _cityCode && p.name == controller.text,
                      ),
                _ => _barangays.any((p) => p.name == controller.text),
              };
              return selected
                  ? null
                  : 'Select a valid $label from the suggestions';
            },
            onChanged: (value) {
              final changed = controller.text != value;
              controller.text = value;
              if (changed && label == 'Province') {
                _provinceCode = null;
                _cityCode = null;
                _city.clear();
                _barangay.clear();
                _cityInput?.clear();
                _barangayInput?.clear();
                _cities = [];
                _barangays = [];
                _invalidateLoads('cities');
                _invalidateLoads('barangays');
              } else if (changed && label == 'City/Municipality') {
                _cityCode = null;
                _barangay.clear();
                _barangayInput?.clear();
                _barangays = [];
                _invalidateLoads('barangays');
              }
              _syncAddress();
              if (changed && label != 'Barangay') setState(() {});
            },
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              hintText: label,
              hintStyle: const TextStyle(color: Color(0xFF667085)),
              suffixIcon: loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
              enabledBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: Color(0xFFDBDEE4)),
              ),
              focusedBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: Colors.black),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _province.dispose();
    _city.dispose();
    _barangay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _field(
        'Province',
        _province,
        _provinces,
        loading: _loadingProvinces,
        onSelected: _selectProvince,
      ),
      _field(
        'City/Municipality',
        _city,
        _cities,
        enabled: _provinceCode != null,
        loading: _loadingCities,
        onSelected: _selectCity,
      ),
      _field(
        'Barangay',
        _barangay,
        _barangays,
        enabled: _cityCode != null,
        loading: _loadingBarangays,
        onSelected: (place) {
          _barangay.text = place.name;
          _syncAddress();
          setState(() {});
        },
      ),
      if (_error != null)
        Align(
          alignment: Alignment.centerLeft,
          child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ),
      if (_error != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              if (_provinceCode == null) {
                _load('/provinces/', (items) {
                  _provinces = items;
                }, requestKey: 'provinces');
              } else if (_cityCode == null) {
                _load(
                  '/provinces/${_provinceCode!}/cities-municipalities/',
                  (items) {
                    _cities = items;
                  },
                  requestKey: 'cities',
                );
              } else {
                _load(
                  '/cities-municipalities/${_cityCode!}/barangays/',
                  (items) {
                    _barangays = items;
                  },
                  requestKey: 'barangays',
                );
              }
            },
            child: const Text('Retry'),
          ),
        ),
    ],
  );
}
