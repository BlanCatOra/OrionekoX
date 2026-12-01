#include <flutter/runtime_effect.glsl>

uniform vec2 u_textureSize;
uniform vec4 u_bounds;
uniform vec4 u_radii;
uniform float u_band;
uniform float u_strength;
uniform vec2 u_view;
uniform float u_blurMargin;
uniform sampler2D u_backdrop;
out vec4 fragColor;

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec2 samplePixel = pixel;
  float reflection = 0.0;
  float shade = 0.0;
  vec2 viewExpansion = u_textureSize - u_view;
  bool fullView = min(viewExpansion.x, viewExpansion.y) >= -2.0 &&
                  max(viewExpansion.x, viewExpansion.y) <= u_blurMargin;
  // A tightly cropped backdrop uses the pane's local origin.
  vec2 paneExpansion = abs(u_textureSize - u_bounds.zw);
  bool localPane = !fullView && max(paneExpansion.x, paneExpansion.y) <= 3.0;
  vec2 size = localPane ? u_textureSize : u_bounds.zw;
  vec2 origin = localPane ? vec2(0.0) : u_bounds.xy;
  vec2 halfSize = size * 0.5;
  vec2 point = pixel - origin - halfSize;
  vec2 edge = abs(point) - halfSize;
  if ((fullView || localPane) && max(edge.x, edge.y) <= 1.0) {
    vec2 local = point + halfSize;
    vec2 center = local;
    float radius = 0.0;
    if (local.x < u_radii.x && local.y < u_radii.x) {
      radius = u_radii.x;
      center = vec2(radius);
    } else if (local.x > size.x - u_radii.y && local.y < u_radii.y) {
      radius = u_radii.y;
      center = vec2(size.x - radius, radius);
    } else if (local.x > size.x - u_radii.z && local.y > size.y - u_radii.z) {
      radius = u_radii.z;
      center = size - vec2(radius);
    } else if (local.x < u_radii.w && local.y > size.y - u_radii.w) {
      radius = u_radii.w;
      center = vec2(radius, size.y - radius);
    }
    vec2 corner = local - center;
    float arc = length(corner);
    float depth = arc > 0.0001 ? radius - arc : -max(edge.x, edge.y);
    float band = min(u_band, min(halfSize.x, halfSize.y));
    if (band > 0.0 && depth >= -1.0 && depth < band) {
      vec2 normal = arc > 0.0001
          ? corner / arc
          : (edge.x > edge.y ? vec2(sign(point.x), 0.0) : vec2(0.0, sign(point.y)));
      float slope = 1.0 - smoothstep(0.0, band, max(depth, 0.0));
      samplePixel -= normal * (0.5 * band * slope * u_strength);
      vec2 paneCenter = (u_bounds.xy + u_bounds.zw * 0.5) / max(u_view, vec2(1.0));
      vec2 towardLight = normalize(vec2(-0.3, -0.9) - paneCenter * 0.4);
      float facing = dot(normal, towardLight);
      float rim = slope * slope * u_strength;
      reflection = rim * (0.055 + 0.19 * max(facing, 0.0));
      shade = rim * 0.095 * max(-facing, 0.0);
    }
  }
  vec2 uv = clamp(samplePixel / u_textureSize, vec2(0.0), vec2(1.0));
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
  uv.y = 1.0 - uv.y;
#endif
  fragColor = texture(u_backdrop, uv);
  vec3 light = vec3(1.0, 0.965, 0.91) * fragColor.a;
  fragColor.rgb = mix(fragColor.rgb * (1.0 - shade), light, reflection);
}
