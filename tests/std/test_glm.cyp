import glm, random
from glm import vec2, vec3, vec4, ivec2, ivec3, uvec4, dvec3, bvec3, u8vec4, mat2, mat3, mat4, quat

def near(a, b, e: float = 1e-5) -> bool:
    if isinstance(a, (float, f32)): return glm.equal(float(a), float(b), e)
    else: return glm.all(glm.equal(a, b, e))
def same_turn(a: quat, b: quat) -> bool: return glm.abs(glm.dot(a, b)) > 0.99999
def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
struct Vertex:
    pos: vec3
    uv: vec2
    color: u8vec4

test "making vectors":
    assert vec3() == vec3(0, 0, 0) and vec3(2) == vec3(2, 2, 2) and vec2(3).to_list() == [3, 3]
    assert vec3(vec2(1, 2), 3) == vec3(1, 2, 3) and vec3(1, vec2(2, 3)) == vec3(1, 2, 3) and vec3(vec4(1, 2, 3, 4)) == vec3(1, 2, 3)
    a = vec4(1, 2, 3, 4)
    assert vec4(vec3(1, 2, 3), 4) == a and vec4(1, vec3(2, 3, 4)) == a and vec4(vec2(1, 2), vec2(3, 4)) == a and vec4(vec2(1, 2), 3, 4) == a
    assert vec4(1, vec2(2, 3), 4) == a and vec4(1, 2, vec2(3, 4)) == a and vec4([1, 2, 3, 4]) == a and vec4((1, 2.0, 3, 4)) == a
    assert ivec3(vec3(1.7, -1.7, 3)) == ivec3(1, -1, 3) and dvec3(vec3(0.5)) == dvec3(0.5) and vec3(ivec3(1, 2, 3)) == vec3(1, 2, 3)
    assert fails(lambda: vec3([1, 2])) == "ValueError('3 numbers are needed, not 2')"
    assert fails(lambda: ivec3(3e9)) == "OverflowError('integer overflow')"

test "components and text":
    v = vec4(1, 2.5, -3, 4)
    v.x = 9
    v[1] = 8
    v[-1] = 7
    v[2] += 1
    assert v == vec4(9, 8, -2, 7) and v[-2] == -2 and len(v) == 4 and [c for c in v] == [9, 8, -2, 7]
    assert v.xyz == vec3(9, 8, -2) and v.zw == vec2(-2, 7) and v.a == 7 and vec3(1, 2, 3).xz == vec2(1, 3) and vec2(1, 2).yx == vec2(2, 1)
    x, y, z = vec3(4, 5, 6)
    assert (x, y, z) == (4, 5, 6) and vec3(4, 5, 6).to_tuple() == (4, 5, 6)
    assert repr(vec3(1, 2.5, 1e10)) == "vec3( 1, 2.5, 1e+10 )" and repr(ivec2(3, -4)) == "ivec2( 3, -4 )" and repr(dvec3(0.1)) == "dvec3( 0.1, 0.1, 0.1 )"
    assert str(vec3(1, 2, 3)) == "vec3(            1,            2,            3 )"
    assert fails(lambda: vec3(1)[3]) == "IndexError('index out of range: 3 of 3 components')"
    assert {ivec3(1, 2, 3): "a"}[ivec3(1, 2, 3)] == "a"

test "arithmetic":
    a, b = vec3(1, 2, 3), vec3(4, 5, 6)
    assert a + b == vec3(5, 7, 9) and b - a == vec3(3) and a * b == vec3(4, 10, 18) and b / a == vec3(4, 2.5, 2) and -a == vec3(-1, -2, -3)
    assert a * 2 == 2 * a and 1 + a == vec3(2, 3, 4) and 6 / a == vec3(6, 3, 2) and 1 - a == vec3(0, -1, -2) and a ** 2 == vec3(1, 4, 9) and abs(-a) == a
    a += b
    a *= 0.5
    assert a == vec3(2.5, 3.5, 4.5) and vec3(5.5, -5.5, 3) % 2 == vec3(1.5, 0.5, 1) and vec3(5.5, -5.5, 3) // 2 == vec3(2, -3, 1)
    p = ivec3(-1, 17, 33)
    assert p // 16 == ivec3(-1, 1, 2) and p >> 4 == ivec3(-1, 1, 2) and p & 15 == ivec3(15, 1, 1) and p % 16 == ivec3(15, 1, 1)
    assert ivec3(-7, 7, 8) / 2 == ivec3(-3, 3, 4) and (p | 1) == ivec3(-1, 17, 33) and p ^ p == ivec3() and ~p == ivec3(0, -18, -34) and uvec4(1) << 3 == uvec4(8)
    assert fails(lambda: ivec3(2 ** 31 - 1) + 1) == "OverflowError('integer overflow')" and fails(lambda: vec3(1) / 0)[:17] == "ZeroDivisionError"

test "functions of components":
    v = vec3(1.5, -2.5, 0.25)
    assert glm.floor(v) == vec3(1, -3, 0) and glm.ceil(v) == vec3(2, -2, 1) and glm.trunc(v) == vec3(1, -2, 0) and glm.fract(v) == vec3(0.5, 0.5, 0.25)
    assert glm.round(v) == vec3(2, -3, 0) and glm.roundEven(v) == vec3(2, -2, 0) and glm.sign(v) == vec3(1, -1, 1) and glm.abs(v) == vec3(1.5, 2.5, 0.25)
    assert glm.min(v, 0) == vec3(0, -2.5, 0) and glm.max(v, vec3(1)) == vec3(1.5, 1, 1) and glm.clamp(v, -1, 1) == vec3(1, -1, 0.25) and glm.clamp(5, 1, 3) == 3
    assert glm.min(3, 1, 2) == 1 and glm.max(vec2(1, 5), vec2(3, 2), vec2(2, 2)) == vec2(3, 5)
    assert glm.mix(1.0, 3.0, 0.25) == 1.5 and glm.mix(vec3(0), vec3(4), 0.25) == vec3(1) and glm.mix(vec3(1), vec3(2), bvec3(True, False, True)) == vec3(2, 1, 2)
    assert glm.step(1, vec2(0.5, 1)) == vec2(0, 1) and glm.smoothstep(0, 1, 0.5) == 0.5 and glm.smoothstep(0.0, 2.0, vec2(3, 1)) == vec2(1, 0.5)
    assert glm.mod(-1.5, 1.0) == 0.5 and glm.mod(vec2(-1, 5), 3) == vec2(2, 2) and near(glm.fmod(-1.5, 1.0), -0.5)
    assert near(glm.radians(180), glm.pi()) and near(glm.degrees(vec2(glm.pi(), 0)), vec2(180, 0)) and near(glm.sin(vec2(0, glm.half_pi())), vec2(0, 1))
    assert glm.sqrt(vec2(4, 9)) == vec2(2, 3) and glm.inversesqrt(4) == 0.5 and glm.exp2(3) == 8 and glm.log2(vec2(8, 2)) == vec2(3, 1) and glm.pow(vec2(2, 3), 2) == vec2(4, 9)
    assert near(glm.atan(1, 1), glm.quarter_pi()) and glm.floor(-0.5) == -1.0 and glm.floor(f32(3e9)) == f32(3e9) and glm.round(-0.5) == -1.0
    assert glm.abs(-3) == 3 and near(glm.convertLinearToSRGB(vec3(0.5)), vec3(0.735357)) and near(glm.convertSRGBToLinear(vec4(0.735357, 0, 1, 0.5)), vec4(0.5, 0, 1, 0.5))

test "comparisons":
    a, b = vec3(1, 2, 3), vec3(2, 2, 2)
    assert glm.lessThan(a, b) == bvec3(True, False, False) and glm.greaterThanEqual(a, b) == bvec3(False, True, True) and glm.equal(a, b) == bvec3(False, True, False)
    assert glm.any(glm.notEqual(a, b)) and not glm.all(glm.equal(a, b)) and glm.all(glm.equal(a, a + 1e-6, 1e-4)) and glm.not_(bvec3(True, False, True)) == bvec3(False, True, False)
    assert glm.all(glm.equal(mat4(1), mat4())) and not glm.all(glm.equal(mat4(1), mat4(2), 0.5))

test "lengths and directions":
    assert glm.dot(vec3(1, 2, 3), vec3(4, 5, 6)) == 32 and glm.cross(vec3(1, 0, 0), vec3(0, 1, 0)) == vec3(0, 0, 1) and glm.length(vec2(3, 4)) == 5
    assert glm.distance(vec3(1), vec3(1, 4, 5)) == 5 and glm.length2(vec3(1, 2, 2)) == 9 and near(glm.normalize(vec3(0, 3, 4)), vec3(0, 0.6, 0.8)) and glm.dot(ivec3(1, 2, 3), ivec3(2)) == 12
    assert glm.reflect(vec3(1, -1, 0), vec3(0, 1, 0)) == vec3(1, 1, 0) and glm.faceforward(vec3(0, 1, 0), vec3(0, 1, 0), vec3(0, 1, 0)) == vec3(0, -1, 0)
    assert near(glm.refract(vec3(0, -1, 0), vec3(0, 1, 0), 0.75), vec3(0, -1, 0)) and glm.refract(glm.normalize(vec3(1, -0.1, 0)), vec3(0, 1, 0), 1.5) == vec3(0)
    assert fails(lambda: glm.normalize(vec3(0)))[:17] == "ZeroDivisionError"

test "matrices":
    m = mat4(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)
    assert m[1] == vec4(5, 6, 7, 8) and m[1, 2] == 7 and m[-1] == vec4(13, 14, 15, 16) and glm.row(m, 1) == vec4(2, 6, 10, 14)
    assert m * vec4(1, 0, 0, 0) == vec4(1, 2, 3, 4) and vec4(1, 0, 0, 0) * m == vec4(1, 5, 9, 13) and m * mat4() == m and mat4() @ m == m
    m[3, 0] = 5
    m[0] = vec4(0)
    assert m[3] == vec4(5, 14, 15, 16) and m.c0 == vec4(0) and (m * 2)[3] == vec4(10, 28, 30, 32) and (m + m) == 2 * m and m - m == mat4(0)
    assert glm.transpose(glm.transpose(m)) == m and glm.determinant(mat4(2)) == 16 and glm.determinant(mat3(1, 2, 3, 0, 1, 4, 5, 6, 0)) == 1 and glm.determinant(mat2(1, 2, 3, 4)) == -2
    assert glm.inverse(mat3(1, 2, 3, 0, 1, 4, 5, 6, 0)) == mat3(-24, 18, 5, 20, -15, -4, -5, 4, 1) and glm.inverse(mat2(1, 2, 3, 4)) == mat2(-2, 1, 1.5, -0.5)
    assert mat3(mat4(3)) == mat3(3) and mat4(mat3(3)) == mat4(3, 0, 0, 0, 0, 3, 0, 0, 0, 0, 3, 0, 0, 0, 0, 1) and mat4([[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]) == mat4()
    assert repr(mat2(1, 2, 3, 4)) == "mat2x2(( 1, 2 ), ( 3, 4 ))" and str(mat2(1, 2, 3, 4)) == "[            1 ][            3 ]\n[            2 ][            4 ]"
    assert glm.outerProduct(vec2(1, 2), vec2(3, 4)) == mat2(3, 6, 4, 8) and glm.matrixCompMult(mat2(1, 2, 3, 4), mat2(2)) == mat2(2, 0, 0, 8)
    assert fails(lambda: glm.inverse(mat4(0))) == "ZeroDivisionError('a matrix whose determinant is 0 has no inverse')"

test "moving, turning, looking":
    up = vec3(0, 1, 0)
    m = glm.rotate(glm.translate(vec3(1, 2, 3)), glm.radians(90), up)
    assert near(m * vec4(1, 0, 0, 1), vec4(1, 2, 2, 1)) and near(glm.scale(m, vec3(2)) * vec4(1, 0, 0, 1), vec4(1, 2, 1, 1)) and near(m, glm.translate(vec3(1, 2, 3)) * glm.rotate(glm.radians(90), up))
    assert near(glm.affineInverse(m) * m, mat4()) and near(glm.inverse(m) * m, mat4()) and near(glm.rotate(vec2(1, 0), glm.half_pi()), vec2(0, 1))
    v = glm.lookAt(vec3(0, 0, 5), vec3(0), up)
    assert near(v * vec4(0, 0, 0, 1), vec4(0, 0, -5, 1)) and near(v * vec4(1, 1, 5, 1), vec4(1, 1, 0, 1)) and near(glm.lookAt((0, 0, 5), (0, 0, 0), (0, 1, 0)), v)
    p = glm.perspective(glm.radians(90), 2.0, 1.0, 3.0)
    assert near(p, mat4(0.5, 0, 0, 0, 0, 1, 0, 0, 0, 0, -2, -1, 0, 0, -3, 0))
    near_z, far_z = p * vec4(0, 0, -1, 1), p * vec4(0, 0, -3, 1)
    assert near(near_z.z / near_z.w, -1) and near(far_z.z / far_z.w, 1)
    z = glm.perspectiveZO(1, 1, 100, 0.1) * vec4(0, 0, -100, 1)     # turned round: near and far exchanged
    assert near(z.z / z.w, 0) and near(glm.ortho(0, 800, 600, 0) * vec4(800, 600, 0, 1), vec4(1, -1, 0, 1)) and near(glm.orthoZO(0, 1, 0, 1, 1, 3) * vec4(0, 0, -3, 1), vec4(-1, -1, 1, 1))
    w = glm.project(vec3(0), v, p, (0, 0, 640, 480))
    assert near(w.xy, vec2(320, 240)) and near(glm.unProject(w, v, p, vec4(0, 0, 640, 480)), vec3(0), 1e-4)

test "quaternions":
    up = vec3(0, 1, 0)
    q = glm.angleAxis(glm.radians(90), up)
    assert near(q * vec3(1, 0, 0), vec3(0, 0, -1)) and near(vec3(0, 0, -1) * q, vec3(1, 0, 0)) and near(glm.mat4_cast(q), glm.rotate(glm.radians(90), up)) and near(glm.degrees(glm.angle(q)), 90, 1e-3)
    assert repr(quat()) == "quat( 1, 0, 0, 0 )" and near(glm.axis(q), up) and same_turn(glm.quat_cast(glm.mat3_cast(q)), q) and near(glm.inverse(q) * q, quat())
    assert same_turn(glm.slerp(quat(), q, 0.5), glm.angleAxis(glm.radians(45), up)) and same_turn(glm.slerp(quat(), -q, 1), q) and same_turn(quat(vec3(0, glm.radians(90), 0)), q)
    a = vec3(0.3, -0.5, 1.1)
    assert near(glm.eulerAngles(quat(a)), a) and near(glm.rotation(vec3(1, 0, 0), up) * vec3(1, 0, 0), up) and near(glm.rotation(up, -up) * up, -up)
    assert near(glm.quatLookAt(vec3(1, 0, 0), up) * vec3(0, 0, -1), vec3(1, 0, 0)) and glm.value_ptr(quat(1, 2, 3, 4)) == [2, 3, 4, 1] and quat(1, 2, 3, 4) * 2 == quat(2, 4, 6, 8)

test "bytes and packing":
    assert vec2(1, -2).to_bytes() == b"\x00\x00\x80\x3f\x00\x00\x00\xc0" and len(mat4().to_bytes()) == 64 and ivec2(1, -1).to_bytes() == b"\x01\x00\x00\x00\xff\xff\xff\xff"
    assert glm.value_ptr(mat2(1, 2, 3, 4)) == [1, 2, 3, 4] and u8vec4(1, 2, 3, 255).to_bytes() == b"\x01\x02\x03\xff"
    assert glm.packUnorm4x8(vec4(1, 0, 0.5, 2)) == 0xFF8000FF and near(glm.unpackUnorm4x8(0xFF8000FF), vec4(1, 0, 0.50196, 1)) and glm.packSnorm4x8(vec4(1, -1, 0, 0)) == 0x817F
    assert near(glm.unpackSnorm4x8(0x817F), vec4(1, -1, 0, 0)) and near(glm.unpackUnorm2x16(glm.packUnorm2x16(vec2(0.25, 0.75))), vec2(0.25, 0.75), 1e-4)
    assert near(glm.unpackSnorm2x16(glm.packSnorm2x16(vec2(-0.25, 0.75))), vec2(-0.25, 0.75), 1e-4) and glm.packSnorm3x10_1x2(vec4(1, -1, 0, 0)) == (511 | 513 << 10)
    vs = [Vertex(vec3(1, 2, 3), vec2(0.5), u8vec4(255))] * 2
    vs[1].pos.y = 7
    assert vs[0].pos.y == 2 and vs[1].pos == vec3(1, 7, 3)

test "whole lists give the numbers of the single functions":
    r = random.Random(5)
    num = lambda: f32(r.uniform(-4.0, 4.0))
    for n in [0, 1, 2, 3, 7, 8, 9, 31, 100]:
        m = glm.perspective(1.1, 1.5, 0.1, 90.0) * glm.lookAt(glm.vec3(num(), 3, 9), glm.vec3(0), glm.vec3(0, 1, 0))
        ps = [glm.vec3(num(), num(), num()) for i in range(n)]
        ms = [glm.rotate(glm.translate(p), num(), glm.vec3(0, 1, 0)) for p in ps]
        a, b, c, d, e = glm.transform_points(m, ps), glm.transform_directions(m, ps), glm.project_points(m, ps), glm.normalize_all(ps), glm.multiply_all(m, ms)
        for i in range(n):
            q = m * glm.vec4(ps[i], 1)
            assert a[i] == q.xyz and b[i] == (m * glm.vec4(ps[i], 0)).xyz and c[i] == q.xyz / q.w and d[i] == glm.normalize(ps[i])
            assert e[i] == m * ms[i]
        # in place
        t = list(ps)
        assert glm.project_points(m, t, t) is t and t == c
        k = list(ms)
        glm.multiply_all(m, k, k)
        assert k == e
    failed = 0
    for f in range(3):
        try:
            if f == 0: glm.normalize_all([glm.vec3(1, 2, 3)] * 9 + [glm.vec3(0)])
            elif f == 1: glm.project_points(glm.mat4(0.0), [glm.vec3(1)])
            else: glm.transform_points(glm.mat4(1.0), [glm.vec3(1)] * 3, [glm.vec3(1)] * 2)
        except ZeroDivisionError: failed += 1
        except ValueError: failed += 10
    assert failed == 12
