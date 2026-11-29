import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/settings/option_container.dart';

class NumericOption extends HookWidget {
  final String title;
  final String? description;
  final double value;
  final double step;
  final double min;
  final double max;
  final int decimalPlaces;
  final IconData? icon;
  final String Function(double value)? labelBuilder;
  final void Function(double)? onChanged;
  const NumericOption({
    super.key,
    required this.title,
    required this.value,
    required this.step,
    required this.min,
    required this.max,
    this.description,
    this.decimalPlaces = 1,
    this.icon,
    this.labelBuilder,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final state = useState(value);
    useEffect(() {
      state.value = value;
      return null;
    }, [value]);

    return OptionContainer(
      title: title,
      description: description,
      icon: icon,
      value:
          labelBuilder?.call(state.value) ??
          state.value.toStringAsFixed(decimalPlaces),
      child: Slider(
        padding: const EdgeInsets.symmetric(
          horizontal: LayoutConstants.smallPadding,
        ),
        value: state.value,
        min: min,
        max: max,
        divisions: ((max - min) / step).round(),
        onChanged: (newValue) => state.value = newValue,
        onChangeEnd: (newValue) {
          onChanged?.call(newValue);
        },
      ),
    );
  }
}
