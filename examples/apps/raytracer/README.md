# A ray tracer

Spheres, a checkered floor, two lights with shadows, mirrors, refraction in glass and anti-aliasing in about 250 lines. It
shows structs with operators (no allocation per vector), virtual methods, optional results (`Hit?`) and `parallel [...]`,
which computes the rows of the picture on all cores.

```
cypra run ray.cyp                       a preview made of characters
cypra run ray.cyp 1280 picture.ppm      a picture; most viewers open the PPM format
cypra test ray.cyp                      the tests
cypra build ray.cyp -o ray              a standalone program
```

To change the picture, edit `build_scene()`.
