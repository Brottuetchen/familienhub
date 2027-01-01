import 'package:flutter/material.dart';

import '../models/weather.dart';

IconData weatherIcon(WeatherKind? kind) => switch (kind) {
      WeatherKind.clear => Icons.wb_sunny_outlined,
      WeatherKind.partlyCloudy => Icons.wb_cloudy_outlined,
      WeatherKind.cloudy => Icons.cloud_outlined,
      WeatherKind.fog => Icons.foggy,
      WeatherKind.drizzle || WeatherKind.rain => Icons.umbrella_outlined,
      WeatherKind.sleet || WeatherKind.snow => Icons.ac_unit,
      WeatherKind.thunderstorm => Icons.thunderstorm_outlined,
      null => Icons.thermostat,
    };

/// One line with symbol, temperature and description, e.g. "18 °C · Cloudy".
class WeatherLine extends StatelessWidget {
  final CurrentWeather weather;
  final TextStyle? style;
  final double iconSize;
  const WeatherLine({super.key, required this.weather, this.style, this.iconSize = 20});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = weather.kind?.label;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(weatherIcon(weather.kind), size: iconSize, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label == null ? weather.temperatureLabel : '${weather.temperatureLabel} · $label',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
