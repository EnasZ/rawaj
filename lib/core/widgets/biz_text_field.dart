import 'package:flutter/material.dart';
import 'package:bizflow/core/theme/design_tokens.dart';

/// Reusable labeled text field with RTL/LTR text direction support, icons, and validation.
/// Resolves DEF-01 and DEF-05 across POS, Catalog, and Cash & Shifts screens.
class BizTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hintText;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool obscureText;
  final TextInputType keyboardType;
  final TextDirection? textDirection;
  final bool readOnly;
  final int maxLines;

  const BizTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hintText,
    this.hint,
    this.prefixIcon,
    this.suffixIcon,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
    this.textDirection,
    this.readOnly = false,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveHint = hintText ?? hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label.isNotEmpty) ...[
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
        ],
        TextFormField(
          controller: controller,
          validator: validator,
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          obscureText: obscureText,
          keyboardType: keyboardType,
          textDirection: textDirection,
          readOnly: readOnly,
          maxLines: maxLines,
          decoration: InputDecoration(
            hintText: effectiveHint,
            prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 19) : null,
            suffixIcon: suffixIcon,
            isDense: true,
            constraints: const BoxConstraints(
              minHeight: BizDesignTokens.minControlHeight,
            ),
          ),
        ),
      ],
    );
  }
}

typedef BizFlowTextField = BizTextField;
typedef RawajTextField = BizTextField;
