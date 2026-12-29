# Viewer environment baseline

`test.tscn` provides the source visual baseline. `DayNightEnvironmentController` owns runtime sky, ambient, and directional-light state, while Visual Settings exposes renderer and environment controls.

## Default state

The checked-in scene uses the Day preset with continuous cycling and automatic advancement disabled. Its durable comparison baseline is:

- ACES tonemapping with white point `8.0`;
- neutral background `Color(0.129412, 0.137255, 0.156863)`;
- neutral ambient color with energy `0.08` and no sky contribution;
- SSAO enabled at intensity `0.5`;
- glow and volumetric fog contribution disabled;
- image adjustment enabled with contrast and saturation `1.05`.

These values are renderer presentation settings, not GDTF photometric semantics. Apparent brightness also depends on fixture output, beam angle, distance, surface response, haze, and camera composition.

## Environment controls

Visual Settings can enable the controller, select Dawn, Day, Dusk, Night, or BlackoutNight, or use the normalized continuous cycle. Automatic cycle advancement is opt-in. It also exposes directional-light strengths, day/night ambient energy, horizon controls, and blackout permission.

For technical comparisons, keep the same preset, tonemapper, framing, fog, and visual multipliers. Record any deviations with the comparison. Use artistic presets only after validating fixture behavior against a fixed environment.

## Appearance profiles

The lightbulb in the viewer toolbar opens Visual appearance. Factory profiles
select an environment and fallback ground for the same renderer. Reset
adjustments clears the current ambient and haze edits. Choosing another
profile clears those edits. Choosing the current profile retains them.
See [Visual Appearance Profiles](visual-appearance-profiles.md).

## Atmospheric Smoke

Use the Atmospheric Smoke tab to adjust shaft density and variation in world space.
Structure scale uses metres per tile. Wind and rise use m/s. Enhanced exposes
turbulence, including deformation in still air. New projects and Reset enable Enhanced with Single Sample, density 1.25, variation 1, scale 18 m, turbulence 0.70, rise 0.30 m/s and wind 0.70 m/s at 35°. Scattering, homogeneous extinction and local regions remain opt-in. The first Vector Prism binding or a visible variable fog region acquires the shared field. Blackout needs no atmospheric update loop. Existing PVZ values win and missing pre-refinement settings retain their historical defaults. [Density modes and validation](ATMOSPHERIC_DENSITY_FIELD.md)

Sampling Quality chooses the number of positions evaluated along a shaft. Advanced Directional Scattering adjusts viewing-angle response. Older projects retain Single Sample with scattering disabled. [Controls and validation](ATMOSPHERIC_SAMPLING_AND_SCATTERING.md)

## Atmospheric Extinction

Open **Visual Settings → Atmospheric Smoke** for the [Atmospheric Extinction](ATMOSPHERIC_EXTINCTION.md) project controls. With a positive coefficient and Forward+ / Vector Prism active, extinction temporarily takes precedence over Ambient fog density and native volumetric fog. Its ambient contribution follows the current environment ambient energy, including Blackout Night. Disable extinction or set the coefficient to zero to restore the saved fog behavior.

## Local Atmosphere

Use the [Atmosphere tab](LOCAL_ATMOSPHERE_VOLUMES.md) to create world-space haze. Set **Background shafts** to zero for clear regions outside the volume. The global Atmospheric Extinction and experimental local extinction controls independently affect viewing-path transmission.
