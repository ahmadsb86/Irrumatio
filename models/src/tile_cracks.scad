// What a damaged piece gets on top: cracks lying in the sunk middle of its top and of
// its underside. A ramp's are slanted in code (BuildFx).
// shade: 0
// colour: crack #3a2352
// colour: crack_under #2a1a40
include <clay.scad>

// Each crack runs through its points, [x, y, half width]; the last ones run out thin.
CRACKS = [
	[[-39, 21, 1.8], [-24, 12, 1.5], [-17, 17, 1.6], [-4, 3, 2.2], [9, 6, 1.7], [17, -7, 1.6], [28, -10, 1.3], [39, -25, 1.6]],
	[[-4, 3, 1.8], [-9, -10, 1.5], [-3, -20, 1.2], [-11, -39, 1.4]],
	[[9, 6, 1.5], [14, 20, 1.2], [10, 27, 0.9], [19, 39, 1.2]],
	[[-17, 17, 1.1], [-14, 28, 0.2]],
	[[17, -7, 1.1], [14, -23, 0.2]]];

module cracks(z, up) {
	first = [for (i = 0, o = 0; i < len(CRACKS); o = o + 2 * len(CRACKS[i]), i = i + 1) o];
	polyhedron(
		points = [for (c = CRACKS) for (k = [0:len(c) - 1])
			let (d = c[min(k + 1, len(c) - 1)] - c[max(k - 1, 0)], l = norm([d[0], d[1]]), s = [-d[1], d[0]] / l * c[k][2])
			each [[c[k][0] + s[0], c[k][1] + s[1], z], [c[k][0] - s[0], c[k][1] - s[1], z]]],
		faces = [for (i = [0:len(CRACKS) - 1]) for (k = [0:len(CRACKS[i]) - 2]) let (o = first[i] + 2 * k)
			up ? [o, o + 2, o + 3, o + 1] : [o, o + 1, o + 3, o + 2]]);
}

part("crack") cracks(-0.4, true);
part("crack_under") cracks(-9, false);
