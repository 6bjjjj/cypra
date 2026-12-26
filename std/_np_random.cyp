# numpy.random: Generator (default_rng), and the older functions with one shared generator (np.random.seed, rand, randn ...).
#
# Both reproduce numpy's algorithms: equal seeds give the numbers numpy gives. The exception is multivariate_normal, whose numbers
# depend on the signs of singular vectors. The parameters of the distributions may be arrays. There are no vonmises, wald, zipf,
# logseries, hypergeometric and noncentral distributions, and no bit generators other than PCG64 and MT19937.
# Generator: PCG64 seeded through SeedSequence, ziggurat for normal and exponential. Shared generator: MT19937.

from _np_core import *
from _np_kernel import *
from _np_linalg import svd

extern "math.h" def __builtin_exp(x: float) -> float
extern "math.h" def __builtin_log(x: float) -> float
extern "math.h" def __builtin_log1p(x: float) -> float
extern "math.h" def __builtin_expm1(x: float) -> float
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_pow(x: float, y: float) -> float
extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_fabs(x: float) -> float
extern "math.h" def __builtin_lgamma(x: float) -> float
extern def cys_random_u64() -> int

# Right edges of the 256 layers of the ziggurats; the first number is the width of the layer with the tail.
NORMAL_X = [
    3.910757959524912, 0.21524189598488003, 0.2861745917920715, 0.33573751921442435, 0.3751213328783798, 0.40838913461199033,
    0.4375184022078708, 0.4636343367908815, 0.4874439661392353, 0.509423329602091, 0.5299097206615574, 0.5491517023271645,
    0.5673382570538182, 0.5846167661063788, 0.6011046177559921, 0.6168969900077509, 0.6320722363860606, 0.6466957148949931,
    0.6608225742444191, 0.6744998228372932, 0.6877678927957878, 0.7006618411068143, 0.7132122851909752, 0.7254461409099988,
    0.7373872114342949, 0.7490566620178146, 0.7604734064301074, 0.7716544242245675, 0.7826150233072324, 0.7933690588406226,
    0.8039291169899705, 0.8143066701352146, 0.8245122087522915, 0.8345553540863815, 0.8444449549091533, 0.8541891710081632,
    0.8637955455533082, 0.87327106808886, 0.882622229585165, 0.891855070732941, 0.9009752244612214, 0.9099879534967181,
    0.9188981836495902, 0.9277105334019996, 0.9364293402865748, 0.945058684468165, 0.9536024098810856, 0.9620641432230401,
    0.970447311064224, 0.9787551552942242, 0.986990747099062, 0.9951569996350904, 1.0032566795446725, 1.011292417439995,
    1.0192667174654835, 1.027181966035645, 1.03504043983344, 1.0428443131441483, 1.0505956645909291, 1.0582964833306743,
    1.0659486747621219, 1.0735540657924356, 1.0811144097034033, 1.0886313906539793, 1.0961066278520208, 1.103541679424639,
    1.110938046013575, 1.1182971741193444, 1.1256204592155326, 1.1329092486525332, 1.1401648443681507, 1.1473885054208484,
    1.1545814503599272, 1.161744859445611, 1.1688798767308328, 1.1759876120154515, 1.1830691426826863, 1.1901255154266914,
    1.1971577478794408, 1.2041668301443809, 1.2111537262436987, 1.218119375485481, 1.2250646937565302, 1.2319905747461355,
    1.2388978911056867, 1.2457874955486268, 1.2526602218948968, 1.2595168860637138, 1.266358287018229, 1.273185207665356,
    1.2799984157138176, 1.2867986644932434, 1.2935866937369476, 1.300363230330837, 1.307128989030731, 1.3138846731502203,
    1.3206309752210559, 1.3273685776279256, 1.3340981532193599, 1.3408203658964037, 1.347535871180587, 1.3542453167626347,
    1.3609493430332826, 1.3676485835974759, 1.374343665773166, 1.381035211075855, 1.3877238356899757, 1.3944101509281406,
    1.4010947636792506, 1.4077782768463984, 1.4144612897754707, 1.4211443986753085, 1.4278281970302555, 1.4345132760058918,
    1.4412002248487237, 1.4478896312805758, 1.45458208188841, 1.4612781625102753, 1.4679784586180793, 1.4746835556978553,
    1.481394039628187, 1.4881104970574472, 1.4948335157804935, 1.5015636851154637, 1.5083015962813113, 1.5150478427767144,
    1.5218030207609978, 1.528567729437712, 1.5353425714415139, 1.5421281532290017, 1.5489250854741732, 1.5557339834691761,
    1.5625554675310445, 1.5693901634151233, 1.576238702735906, 1.583101723396029, 1.5899798700241905, 1.5968737944227878,
    1.6037841560260941, 1.6107116223698297, 1.617656869573015, 1.624620582833034, 1.6316034569348727, 1.638606196775547,
    1.6456295179047817, 1.6526741470830553, 1.659740822858182, 1.666830296161665, 1.6739433309261247, 1.6810807047251735,
    1.688243209437195, 1.6954316519345614, 1.702646854799923, 1.7098896570713016, 1.7171609150178229, 1.7244615029480448,
    1.7317923140529632, 1.7391542612859117, 1.7465482782817225, 1.7539753203176716, 1.7614363653189102, 1.7689324149112684,
    1.7764644955245228, 1.7840336595494415, 1.7916409865521625, 1.7992875845497203, 1.8069745913508208, 1.8147031759662826,
    1.8224745400938858, 1.830289919682757, 1.8381505865828067, 1.8460578502851857, 1.8540130597602023, 1.8620176053996746,
    1.8700729210712674, 1.8781804862929965, 1.8863418285367834, 1.8945585256707052, 1.9028322085504297, 1.9111645637712535,
    1.9195573365931882, 1.9280123340526658, 1.9365314282756947, 1.9451165600086784, 1.9537697423846467, 1.962493064944363,
    1.9712886979336592, 1.9801588969004766, 1.989106007617438, 1.9981324713584196, 2.0072408305605287, 2.016433734906204,
    2.025713947863854, 2.035084353729619, 2.0445479652175313, 2.054107931650652, 2.063767547811732, 2.0735302635187427,
    2.083399693998304, 2.0933796311387916, 2.1034740557148766, 2.1136871506866526, 2.1240233156895227, 2.134487182846016,
    2.145083634047888, 2.1558178198767366, 2.1666951803543077, 2.1777214677402923, 2.1889027716263603, 2.200245546611276,
    2.2117566428841604, 2.22344334009251, 2.235313384929921, 2.247375032947389, 2.259637095173787, 2.2721089902283813,
    2.284800802724492, 2.2977233489028634, 2.310888250601372, 2.3243080188711325, 2.3379961487965284, 2.3519672273791445,
    2.366237056717291, 2.3808227951720857, 2.3957431197819274, 2.4110184139011195, 2.4266709849371466, 2.442725318200364,
    2.459208374334705, 2.476149939670523, 2.4935830412710467, 2.511544441626694, 2.530075232159854, 2.549221550324783,
    2.5690354526818435, 2.589575986708286, 2.610910518488823, 2.6331163936315822, 2.656283037576743, 2.6805146432857447,
    2.705933656123062, 2.7326853590440114, 2.7609440052799865, 2.7909211740019275, 2.8228773968264433, 2.857138730873225,
    2.8941210536134125, 2.934366867208888, 2.9786032798818436, 3.027837791769594, 3.0835261320021434, 3.147889289518001,
    3.224575052047802, 3.320244733839826, 3.4492782985614316, 3.654152885361009
]
EXPONENTIAL_X = [
    8.69711747013105, 0.06385216381500348, 0.10483850756582018, 0.1373049809400138, 0.1651276225641883, 0.18995868962243279,
    0.21267151063096745, 0.23379048305967554, 0.25365836338591286, 0.2725131854784655, 0.29052795549123117, 0.3078329546749329,
    0.32452911701691006, 0.3406964810648498, 0.3563997602583944, 0.37169214532991784, 0.38661797794112024, 0.4012146788962784,
    0.415514169600357, 0.4295439402254113, 0.44332786607355296, 0.45688684093142073, 0.47023927508216945, 0.48340149165346225,
    0.4963880455186716, 0.509211982443655, 0.5218850515921356, 0.5344178812371662, 0.5468201251633111, 0.5591005855115413,
    0.571267316532589, 0.5833277127487703, 0.5952885842915036, 0.6071562216203008, 0.6189364513948767, 0.630634684933491,
    0.642255960424537, 0.6538049798476656, 0.6652861413926786, 0.6767035680295234, 0.6880611327737486, 0.6993624811032326,
    0.7106110509096557, 0.7218100903087569, 0.7329626735843661, 0.7440717155005088, 0.7551399841819829, 0.7661701127354354,
    0.7771646097591305, 0.7881258688694932, 0.7990561773554878, 0.8099577240574191, 0.8208326065544125, 0.8316828377342739,
    0.8425103518103693, 0.853317009842374, 0.8641046048110052, 0.8748748662910258, 0.8856294647617523, 0.8963700155898907,
    0.907098082715691, 0.917815182070045, 0.9285227847472112, 0.939222319955263, 0.9499151777640766, 0.9606027116686671,
    0.9712862409839039, 0.9819670530850632, 0.9926464055072765, 1.0033255279156974, 1.0140056239570971, 1.0246878730026179,
    1.035373431790529, 1.0460634359770447, 1.0567590016025519, 1.067461226479968, 1.0781711915113728, 1.0888899619385473,
    1.0996185885325978, 1.1103581087274115, 1.1211095477013306, 1.1318739194110787, 1.1426522275816728, 1.1534454666557747,
    1.1642546227056791, 1.1750806743109117, 1.1859245934042024, 1.196787346088403, 1.2076698934267613, 1.2185731922087903,
    1.229498195693849, 1.2404458543344064, 1.2514171164808525, 1.2624129290696153, 1.2734342382962411, 1.2844819902750126,
    1.2955571316866008, 1.306660610415174, 1.3177933761763245, 1.3289563811371163, 1.3401505805295046, 1.351376933258335,
    1.3626364025050866, 1.3739299563284901, 1.3852585682631218, 1.3966232179170417, 1.4080248915695353, 1.4194645827699828,
    1.4309432929388795, 1.4424620319720123, 1.4540218188487932, 1.4656236822457451, 1.4772686611561334, 1.4889578055167456,
    1.5006921768428165, 1.5124728488721169, 1.524300908219226, 1.5361774550410319, 1.5481036037145133, 1.5600804835278879,
    1.5721092393862295, 1.5841910325326887, 1.5963270412864832, 1.6085184617988582, 1.6207665088282577, 1.6330724165359911,
    1.6454374393037234, 1.6578628525741725, 1.670349953716452, 1.6829000629175537, 1.6955145241015377, 1.7081947058780576,
    1.720942002521935, 1.7337578349855711, 1.746643651946074, 1.7596009308890743, 1.772631179231305, 1.7857359354841253,
    1.7989167704602904, 1.8121752885263902, 1.8255131289035191, 1.8389319670188793, 1.852433515911175, 1.8660195276928275,
    1.8796917950722107, 1.8934521529393078, 1.907302480018387, 1.9212447005915276, 1.9352807862970511, 1.9494127580071845,
    1.963642687789548, 1.9779727009573602, 1.9924049782135764, 2.006941757894518, 2.021585338318926, 2.0363380802487696,
    2.051202409468585, 2.0661808194905755, 2.0812758743932247, 2.0964902118017146, 2.1118265460190417, 2.127287671317368,
    2.1428764653998416, 2.1585958930438855, 2.1744490099377747, 2.19043896672322, 2.2065690132576634, 2.2228425031110364,
    2.2392628983129086, 2.255833774367219, 2.272558825553155, 2.2894418705322694, 2.30648685828358, 2.3236978743901964,
    2.341079147703035, 2.3586350574093373, 2.376370140536141, 2.3942890999214583, 2.4123968126888706, 2.4306983392644197,
    2.4491989329782498, 2.467904050297365, 2.48681936174021, 2.505950763528594, 2.525304390037828, 2.54488662711187,
    2.5647041263169053, 2.5847638202141408, 2.6050729387408356, 2.6256390267977885, 2.6464699631518096, 2.667573980773267,
    2.688959688741804, 2.710636095867929, 2.732612636194701, 2.7548991965623455, 2.777506146439757, 2.8004443702507382,
    2.8237253024500353, 2.847360965635189, 2.8713640120155364, 2.895747768600142, 2.920526286512741, 2.9457143948950457,
    2.9713277599210897, 2.9973829495161306, 3.0238975044556766, 3.0508900166154556, 3.0783802152540907, 3.1063890623398245,
    3.134938858084441, 3.1640533580259733, 3.1937579032122407, 3.2240795652862646, 3.2550473085704503, 3.286692171599069,
    3.319047470970749, 3.35214903090011, 3.386035442460302, 3.4207483572511204, 3.4563328211327606, 3.49283765477406,
    3.530315889129344, 3.5688252656483375, 3.6084288131289095, 3.6491955157608538, 3.691201090237419, 3.7345288940397974,
    3.779270992411668, 3.8255294185223367, 3.873417670399509, 3.9230625001354897, 3.9746060666737884, 4.028208544647937,
    4.084051310408298, 4.1423408656640515, 4.203313713735184, 4.267242480277366, 4.334443680317273, 4.405287693473573,
    4.480211746528422, 4.559737061707351, 4.644491885420085, 4.735242996601741, 4.832939741025113, 4.938777085901251,
    5.054288489981305, 5.181487281301501, 5.323090505754399, 5.4828906275260625, 5.666410167454034, 5.8821443157954,
    6.144164665772473, 6.47837849383257, 6.941033629377213, 7.69711747013105
]

# For each layer: how many of the 2**bits positions lie inside for certain, and the height at the edge
struct _Ziggurat:
    x: list[float]
    inside: list[u64]
    height: list[float]
def _ziggurat(edges: list[float], unit: float, normal: bool) -> _Ziggurat:
    height = [__builtin_exp(-0.5 * v * v if normal else -v) for v in edges]
    height[0] = 1.0
    inside = [u64(0)] * 256
    for i in range(256):
        before = edges[255] if i == 0 else edges[i - 1] if i > 1 else 0.0
        inside[i] = u64(int(before / edges[i] * unit))
    return _Ziggurat([v / unit for v in edges], inside, height)
_normal = _ziggurat(NORMAL_X, 4503599627370496.0, True)
_exponential = _ziggurat(EXPONENTIAL_X, 9007199254740992.0, False)

struct _Hash:
    k: u64
    def mix(self, value: u64) -> u64:
        v = value ^ self.k
        self.k = self.k *% 0x931e8875 & 0xFFFFFFFF
        v = v *% self.k & 0xFFFFFFFF
        return v ^ v >> 16
# SeedSequence(seed).generate_state(4)
def _spread_seed(seed: int) -> list[u64]:
    words = [u64(seed) & 0xFFFFFFFF, u64(seed) >> 32]
    h = _Hash(0x43b0d7e5)
    pool = [h.mix(words[0]), h.mix(words[1]), h.mix(0), h.mix(0)]
    for i in range(4):
        for j in range(4):
            if i != j:
                r = 0xca01f9dd *% pool[j] -% 0x4973f715 *% h.mix(pool[i]) & 0xFFFFFFFF
                pool[j] = r ^ r >> 16
    out: list[u64] = []
    k: u64 = 0x8b51f9dd
    for i in range(8):
        v = pool[i % 4] ^ k
        k = k *% 0x58f38ded & 0xFFFFFFFF
        v = v *% k & 0xFFFFFFFF
        out.append(v ^ v >> 16)
    return [out[2 * i] | out[2 * i + 1] << 32 for i in range(4)]
def _high_product(a: u64, b: u64) -> u64:
    a0, a1 = a & 0xFFFFFFFF, a >> 32
    b0, b1 = b & 0xFFFFFFFF, b >> 32
    t = a1 *% b0 +% (a0 *% b0 >> 32)
    u = a0 *% b1 +% (t & 0xFFFFFFFF)
    return a1 *% b1 +% (t >> 32) +% (u >> 32)

# What both generators have in common: everything is made of next_u64 and next_u32.
# What both generators can do with their uniform, normal and exponential numbers
class _Distributions:
    def next_float(self) -> float: return 0.0
    def next_normal(self) -> float: return 0.0
    def next_exponential(self) -> float: return 0.0
    def _old(self) -> bool: return False            # the older functions calculate a few things in another way
    def _binomial_one(self, n: int, p: float) -> int: return 0
    def _poisson_one(self, lam: float) -> int: return 0
    def _gamma(self, shape: float) -> float:
        if shape == 1.0: return self.next_exponential()
        if shape == 0.0: return 0.0
        if shape < 1.0:
            while True:
                u = self.next_float()
                v = self.next_exponential()
                if u <= 1.0 - shape:
                    x = __builtin_pow(u, 1.0 / shape)
                    if x <= v: return x
                else:
                    y = -__builtin_log((1.0 - u) / shape)
                    x = __builtin_pow(1.0 - shape + shape * y, 1.0 / shape)
                    if x <= v + y: return x
        b = shape - 1.0 / 3.0
        c = 1.0 / __builtin_sqrt(9.0 * b)
        while True:
            x = self.next_normal()
            v = 1.0 + c * x
            while v <= 0.0:
                x = self.next_normal()
                v = 1.0 + c * x
            v = v * v * v
            u = self.next_float()
            if u < 1.0 - 0.0331 * (x * x) * (x * x): return b * v
            if (__builtin_log(u) if u > 0.0 else -1e999) < 0.5 * x * x + b * (1.0 - v + __builtin_log(v)): return b * v
    def _beta(self, a: float, b: float) -> float:
        if a > 1.0 or b > 1.0:
            x = self._gamma(a)
            return x / (x + self._gamma(b))
        while True:
            u = self.next_float()
            v = self.next_float()
            x = __builtin_pow(u, 1.0 / a)
            y = __builtin_pow(v, 1.0 / b)
            if x + y <= 1.0 and u + v > 0.0:
                if x + y > 0.0: return x / (x + y)
                p, q = __builtin_log(u) / a, __builtin_log(v) / b
                m = max(p, q)
                return __builtin_exp(p - m - __builtin_log(__builtin_exp(p - m) + __builtin_exp(q - m)))
    def _geometric(self, p: float) -> int:
        if p >= 1.0 / 3.0:
            k = 1
            total = part = p
            u = self.next_float()
            while u > total:
                part *= 1.0 - p
                total += part
                k += 1
            return k
        e = -__builtin_log1p(-self.next_float()) if self._old() else self.next_exponential()
        z = __builtin_ceil(-e / __builtin_log1p(-p))
        return 9223372036854775807 if z >= 9.223372036854776e+18 else int(z)
    def _signed_log(self, kind: int, loc: float, scale: float) -> float:
        # 0: laplace, 1: gumbel, 2: logistic
        while True:
            u = self.next_float()
            if kind == 0:
                if u >= 0.5: return loc - scale * __builtin_log(2.0 - u - u)
                if u > 0.0: return loc + scale * __builtin_log(u + u)
            elif kind == 1:
                if u > 0.0: return loc - scale * __builtin_log(-__builtin_log(1.0 - u))
            elif u > 0.0: return loc + scale * __builtin_log(u / (1.0 - u))
    def standard_gamma(self, shape, size=None): return _drawn(self, lambda g, a, b: g._gamma(a), _not_negative(shape, "shape"), 0.0, size)
    def gamma(self, shape, scale=1.0, size=None): return _drawn(self, lambda g, a, b: b * g._gamma(a), _not_negative(shape, "shape"), _not_negative(scale, "scale"), size)
    def beta(self, a, b, size=None): return _drawn(self, lambda g, p, q: g._beta(p, q), _positive_only(a, "a"), _positive_only(b, "b"), size)
    def chisquare(self, df, size=None): return _drawn(self, lambda g, a, b: 2.0 * g._gamma(a / 2.0), _positive_only(df, "df"), 0.0, size)
    def f(self, dfnum, dfden, size=None): return _drawn(self, lambda g, a, b: _ratio(g, a, b), _positive_only(dfnum, "dfnum"), _positive_only(dfden, "dfden"), size)
    def standard_t(self, df, size=None): return _drawn(self, lambda g, a, b: _student(g, a), _positive_only(df, "df"), 0.0, size)
    def standard_cauchy(self, size=None): return _drawn(self, lambda g, a, b: _cauchy(g), 0.0, 0.0, size)
    def pareto(self, a, size=None): return _drawn(self, lambda g, p, b: __builtin_exp(g.next_exponential() / p) - 1.0 if g._old() else __builtin_expm1(g.next_exponential() / p), _positive_only(a, "a"), 0.0, size)
    def weibull(self, a, size=None): return _drawn(self, lambda g, p, b: 0.0 if p == 0.0 else __builtin_pow(g.next_exponential(), 1.0 / p), _not_negative(a, "a"), 0.0, size)
    def power(self, a, size=None): return _drawn(self, lambda g, p, b: __builtin_pow(1.0 - __builtin_exp(-g.next_exponential()), 1.0 / p) if g._old() else __builtin_pow(-__builtin_expm1(-g.next_exponential()), 1.0 / p), _positive_only(a, "a"), 0.0, size)
    def laplace(self, loc=0.0, scale=1.0, size=None): return _drawn(self, lambda g, a, b: g._signed_log(0, a, b), loc, _not_negative(scale, "scale"), size)
    def gumbel(self, loc=0.0, scale=1.0, size=None): return _drawn(self, lambda g, a, b: g._signed_log(1, a, b), loc, _not_negative(scale, "scale"), size)
    def logistic(self, loc=0.0, scale=1.0, size=None): return _drawn(self, lambda g, a, b: g._signed_log(2, a, b), loc, _not_negative(scale, "scale"), size)
    def rayleigh(self, scale=1.0, size=None): return _drawn(self, lambda g, a, b: a * __builtin_sqrt(-2.0 * __builtin_log1p(-g.next_float())) if g._old() else a * __builtin_sqrt(2.0 * g.next_exponential()), _not_negative(scale, "scale"), 0.0, size)
    def lognormal(self, mean=0.0, sigma=1.0, size=None): return _drawn(self, lambda g, a, b: __builtin_exp(a + b * g.next_normal()), mean, _not_negative(sigma, "sigma"), size)
    def triangular(self, left: float, mode: float, right: float, size=None):
        if left > mode: raise ValueError("left > mode")
        if mode > right: raise ValueError("mode > right")
        if left == right: raise ValueError("left == right")
        return _sample(self, lambda g: _triangular(g.next_float(), left, mode, right), size)
    def geometric(self, p, size=None):
        return _drawn(self, lambda g, a, b: g._geometric(a), _probability(p), 0.0, size)
    def negative_binomial(self, n, p, size=None): return _drawn(self, lambda g, a, b: g._poisson_one((1.0 - b) / b * g._gamma(a)), _positive_only(n, "n"), _probability(p), size)
    # How often each of the outcomes with the probabilities pvals comes up in n experiments
    def multinomial(self, n: int, pvals, size=None):
        p = flat_copy(as_type(0.0, asarray(pvals)))
        if sum(p[:-1]) > 1.0 + 1e-12: raise ValueError("sum(pvals[:-1].astype(np.float64)) > 1.0. The pvals array is cast to 64-bit floating point prior to checking the sum. Precision changes when casting may cause problems even if the sum of the original pvals is valid.")
        return _vectors(len(p), size, lambda: self._outcomes(n, p))
    def _outcomes(self, n: int, p: list[float]) -> list[int]:
        out = [0] * len(p)
        left, rest = 1.0, n
        for j in range(len(p) - 1):
            out[j] = self._binomial_one(rest, p[j] / left)
            rest -= out[j]
            if rest <= 0: break
            left -= p[j]
        if rest > 0: out[len(p) - 1] = rest
        return out
    def dirichlet(self, alpha, size=None):
        a = flat_copy(as_type(0.0, asarray(alpha)))
        if any(x < 0.0 or x != x for x in a) or not self._old() and max(a) < 0.1 and any(x == 0.0 for x in a): raise ValueError("alpha < 0")
        return _vectors(len(a), size, lambda: self._shares(a))
    def _shares(self, a: list[float]) -> list[float]:
        n = len(a)
        out = [0.0] * n
        if not self._old() and max(a) < 0.1:
            rest = [0.0] * n                    # the sums of what follows
            for j in range(n - 2, -1, -1): rest[j] = rest[j + 1] + a[j + 1]
            t = 1.0
            for j in range(n - 1):
                v = self._beta(a[j], rest[j])
                out[j] = t * v
                t *= 1.0 - v
            out[n - 1] = t
            return out
        for j in range(n): out[j] = self._gamma(a[j])
        s = 0.0
        for v in out: s += v
        return [v * (1.0 / s) for v in out]
    # Vectors with this mean and covariance
    def multivariate_normal(self, mean, cov, size=None, check_valid: str = "warn", tol: float = 1e-8, method: str = "svd"):
        m = as_type(0.0, asarray(mean))
        n = m.size
        c = as_type(0.0, asarray(cov))
        if c.shape[0] != n or c.shape[1] != n: raise ValueError("mean and cov must have same length")
        u, s, v = svd(c)
        # the factor f with cov = f.T @ f
        f = v * unary(Sqrt(), s).reshape((n, 1))
        if not self._old(): f = u.T * unary(Sqrt(), s).reshape((n, 1))
        return _vectors(n, size, lambda: flat_copy(m + matmul(fresh([self.next_normal() for _ in range(n)], (n,)), f)))

# n numbers for every element of an array of the shape `size`
def _vectors(n: int, size=None, draw=None):
    if size is None: return fresh(draw(), (n,))
    else:
        s = dims(size)
        out = draw() if count(s) > 0 else draw()[:0]
        for _ in range(count(s) - 1): out.extend(draw())
        return fresh(out, s + (n,))
# f(g, a, b) for numbers, or for every pair of elements when a parameter is an array
def _drawn(g, f, a, b, size=None):
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        x, y = float(a), float(b)
        return _sample(g, lambda h: f(h, x, y), size)
    else:
        u, v = as_type(0.0, asarray(a)), as_type(0.0, asarray(b))
        if size is None: return _drawn_as(g, f, u, v, broadcast(u.shape, v.shape))
        else: return _drawn_as(g, f, u, v, dims(size))
def _drawn_as(g, f, a, b, s):
    u, v = flat_copy(broadcast_to(a, s)), flat_copy(broadcast_to(b, s))
    return fresh([f(g, u[i], v[i]) for i in range(count(s))], s)
def _checked(x, name: str, ok):
    if isinstance(x, (int, float)):
        if not ok(float(x)): raise ValueError(name)
    else:
        for v in flat_copy(as_type(0.0, asarray(x))):
            if not ok(v): raise ValueError(name)
    return x
def _not_negative(x, name: str): return _checked(x, f"{name} < 0", lambda v: v >= 0.0)
def _positive_only(x, name: str): return _checked(x, f"{name} <= 0", lambda v: v > 0.0)
def _probability(p): return _checked(p, "p <= 0, p > 1 or p contains NaNs", lambda v: v > 0.0 and v <= 1.0)
def _ratio(g, a: float, b: float) -> float:
    x = 2.0 * g._gamma(a / 2.0) * b
    return x / (2.0 * g._gamma(b / 2.0) * a)
def _student(g, df: float) -> float:
    n = g.next_normal()
    return __builtin_sqrt(df / 2.0) * n / __builtin_sqrt(g._gamma(df / 2.0))
def _cauchy(g) -> float:
    x = g.next_normal()
    return x / g.next_normal()
def _triangular(u: float, left: float, mode: float, right: float) -> float:
    base = right - left
    if u <= (mode - left) / base: return left + __builtin_sqrt(u * ((mode - left) * base))
    return right - __builtin_sqrt((1.0 - u) * ((right - mode) * base))

class Generator(_Distributions):
    _hi: u64
    _lo: u64
    _inc_hi: u64
    _inc_lo: u64
    _half: u64
    _has_half: bool
    def __init__(self, seed: int? = None):
        s = _spread_seed(seed ?? cys_random_u64() & 0x7FFFFFFFFFFFFFFF)
        self._half = 0
        self._has_half = False
        self._inc_hi = s[2] << 1 | s[3] >> 63
        self._inc_lo = s[3] << 1 | 1
        self._hi = self._inc_hi
        self._lo = self._inc_lo
        lo = self._lo +% s[1]
        self._hi = self._hi +% s[0] +% (u64(1) if lo < s[1] else u64(0))
        self._lo = lo
        self._step()
    def _step(self):
        a = self._lo
        lo = a *% 4865540595714422341
        hi = self._hi *% 4865540595714422341 +% a *% 2549297995355413924 +% _high_product(a, 4865540595714422341)
        low = lo +% self._inc_lo
        self._hi = hi +% self._inc_hi +% (u64(1) if low < lo else u64(0))
        self._lo = low
    def next_u64(self) -> u64:
        self._step()
        x = self._hi ^ self._lo
        r = self._hi >> 58
        return x >> r | x << (64 - r & 63)
    # each 64-bit number serves twice
    def next_u32(self) -> u64:
        if self._has_half:
            self._has_half = False
            return self._half
        x = self.next_u64()
        self._half = x >> 32
        self._has_half = True
        return x & 0xFFFFFFFF
    def next_float(self) -> float: return float(self.next_u64() >> 11) * 1.1102230246251565e-16
    # 0 .. most, all equally likely (Lemire)
    def _below(self, most: u64) -> u64:
        if most == 0: return 0
        if most == 0xFFFFFFFF: return self.next_u32()
        n = most + 1
        if most < 0xFFFFFFFF:
            m = self.next_u32() *% n
            if (m & 0xFFFFFFFF) < n:
                least = (0xFFFFFFFF - most) % n
                while (m & 0xFFFFFFFF) < least: m = self.next_u32() *% n
            return m >> 32
        x = self.next_u64()
        low = x *% n
        if low < n:
            least = (0xFFFFFFFFFFFFFFFF - most) % n
            while low < least:
                x = self.next_u64()
                low = x *% n
        return _high_product(x, n)
    def next_normal(self) -> float:
        while True:
            r = self.next_u64()
            i = int(r & 255)
            negative = r >> 8 & 1 == 1
            k = r >> 9 & 0xFFFFFFFFFFFFF
            x = float(k) * _normal.x[i]
            if negative: x = -x
            if k < _normal.inside[i]: return x
            if i == 0:
                while True:
                    a = -0.27366123732975827 * __builtin_log1p(-self.next_float())
                    b = -__builtin_log1p(-self.next_float())
                    if b + b > a * a: return -(3.654152885361009 + a) if k >> 8 & 1 == 1 else 3.654152885361009 + a
            elif (_normal.height[i - 1] - _normal.height[i]) * self.next_float() + _normal.height[i] < __builtin_exp(-0.5 * x * x): return x
    def next_exponential(self) -> float:
        while True:
            r = self.next_u64() >> 3
            i = int(r & 255)
            k = r >> 8
            x = float(k) * _exponential.x[i]
            if k < _exponential.inside[i]: return x
            if i == 0: return 7.69711747013105 - __builtin_log1p(-self.next_float())
            if (_exponential.height[i - 1] - _exponential.height[i]) * self.next_float() + _exponential.height[i] < __builtin_exp(-x): return x

    # size: nothing for one number, an int or a tuple for an array
    def random(self, size=None): return _sample(self, lambda g: g.next_float(), size)
    def standard_normal(self, size=None): return _sample(self, lambda g: g.next_normal(), size)
    def normal(self, loc=0.0, scale=1.0, size=None): return _drawn(self, lambda g, a, b: a + b * g.next_normal(), loc, _not_negative(scale, "scale"), size)
    def uniform(self, low=0.0, high=1.0, size=None): return _drawn(self, lambda g, a, b: a + _width(a, b) * g.next_float(), low, high, size)
    def standard_exponential(self, size=None): return _sample(self, lambda g: g.next_exponential(), size)
    def exponential(self, scale=1.0, size=None): return _drawn(self, lambda g, a, b: a * g.next_exponential(), _not_negative(scale, "scale"), 0.0, size)
    def _binomial_one(self, n: int, p: float) -> int: return _binomial(self, n, p)
    def _poisson_one(self, lam: float) -> int: return _poisson(self, lam)
    def bytes(self, length: int) -> list[u8]: return _random_bytes(self, length)
    def integers(self, low: int, high: int? = None, size=None, dtype=None, endpoint: bool = False):
        a, b = (0, low) if high is None else (low, high)
        if not endpoint: b -= 1
        if a > b: raise ValueError("high <= 0" if high is None else "low >= high")
        most = u64(b -% a) if b -% a >= 0 else u64(b -% a & 0x7FFFFFFFFFFFFFFF) | 0x8000000000000000
        return _sample(self, lambda g: a +% _signed(g._below(most)), size)
    def poisson(self, lam=1.0, size=None): return _drawn(self, lambda g, a, b: _poisson(g, a), _checked(lam, "lam < 0 or lam is NaN", lambda v: v >= 0.0), 0.0, size)
    def binomial(self, n, p, size=None): return _drawn(self, lambda g, a, b: _binomial(g, int(a), b), _checked(n, "n < 0", lambda v: v >= 0.0), _checked(p, "p < 0, p > 1 or p is NaN", lambda v: v >= 0.0 and v <= 1.0), size)
    def shuffle(self, x): _shuffle(x, lambda i: _masked(self, u64(i)))
    def permutation(self, x):
        if isinstance(x, int):
            a = arange(x)
            self.shuffle(a)
            return a
        else:
            a = asarray(x)
            s = a.shape
            if isinstance(s, tuple[int]):
                b = a.copy()
                self.shuffle(b)
                return b
            else: return a[self.permutation(s[0])]
    def choice(self, a, size=None, replace: bool = True, p=None):
        n = a if isinstance(a, int) else len(a)
        if n <= 0: raise ValueError("a must be a positive integer unless no samples are taken" if isinstance(a, int) else "a cannot be empty unless no samples are taken")
        if p is None:
            if size is None: return _chosen(a, self.integers(0, n, size))
            elif replace: return _chosen(a, self.integers(0, n, size))
            else: return _chosen(a, fresh(self._distinct(n, count(dims(size))), dims(size)))
        else:
            q = flat_copy(as_type(0.0, asarray(p)))
            _check_p(q, n)
            if size is None: return _chosen(a, _by_weight(q, self.random(size)))
            elif replace: return _chosen(a, _by_weight(q, self.random(size)))
            else: return _chosen(a, fresh(_weighted_distinct(q, count(dims(size)), lambda: self.next_float()), dims(size)))
    def _distinct(self, n: int, k: int) -> list[int]:
        if k > n: raise ValueError("Cannot take a larger sample than population when replace is False")
        if n > 10000 and k > n // 50:
            xs = list(range(n))
            for i in range(n - 1, max(n - k, 1) - 1, -1):
                j = int(self._below(u64(i)))
                xs[i], xs[j] = xs[j], xs[i]
            return xs[n - k:]
        # Floyd's method
        out: list[int] = []
        seen: set[int] = set()
        for j in range(n - k, n):
            v = int(self._below(u64(j)))
            if v in seen: v = j
            seen.add(v)
            out.append(v)
        for i in range(k - 1, 0, -1):
            j = int(self._below(u64(i)))
            out[i], out[j] = out[j], out[i]
        return out

def _random_bytes(g, n: int) -> list[u8]:
    out: list[u8] = []
    while len(out) < n:
        v = int(g.next_u32())
        for k in range(4):
            if len(out) < n: out.append(u8(v >> 8 * k & 255))
    return out
def _signed(x: u64) -> int: return int(x) if x < 0x8000000000000000 else int(x - 0x8000000000000000) -% 9223372036854775807 -% 1
# 0 .. most by drawing just enough bits until the number fits
def _masked(g, most: u64) -> u64:
    if most == 0: return 0
    mask = most
    for s in [1, 2, 4, 8, 16, 32]: mask = mask | mask >> s
    while True:
        x = (g.next_u32() if most <= 0xFFFFFFFF else g.next_u64()) & mask
        if x <= most: return x
def _width(low: float, high: float) -> float:
    if not high - low - (high - low) == 0.0: raise OverflowError("high - low range exceeds valid bounds")
    return high - low
def _sample(g, f, size=None):
    if size is None: return f(g)
    else:
        s = dims(size)
        return fresh([f(g) for _ in range(count(s))], s)
def _chosen(a, k):
    if isinstance(a, int): return k
    else: return asarray(a)[k]
def _by_weight(p: list[float], u):
    c: list[float] = []
    t = 0.0
    for v in p:
        t += v
        c.append(t)
    for i in range(len(c)): c[i] = c[i] / t
    return searchsorted(c, u, "right")
def _check_p(p: list[float], n: int):
    if len(p) != n: raise ValueError("a and p must have same size")
    if any([v < 0.0 for v in p]): raise ValueError("Probabilities are not non-negative")
    if __builtin_fabs(sum(p) - 1.0) > 1e-8: raise ValueError("Probabilities do not sum to 1. See Notes section of docstring for more information.")
def _weighted_distinct(p: list[float], k: int, draw) -> list[int]:
    if k > len(p): raise ValueError("Cannot take a larger sample than population when replace is False")
    if sum([1 for v in p if v > 0.0]) < k: raise ValueError("Fewer non-zero entries in p than size")
    out: list[int] = []
    while len(out) < k:
        u = [draw() for _ in range(k - len(out))]
        for i in out: p[i] = 0.0
        found = _by_weight(p, fresh(u, (len(u),)))
        fresh_ones: list[int] = []
        for i in found._d:
            if i not in fresh_ones: fresh_ones.append(i)
        out += fresh_ones
    return out
def _shuffle(x, below):
    if isinstance(x, list):
        for i in range(len(x) - 1, 0, -1):
            j = int(below(i))
            x[i], x[j] = x[j], x[i]
    else:
        s = x.shape
        for i in range(s[0] - 1, 0, -1):
            j = int(below(i))
            if isinstance(s, tuple[int]):
                p, q = x._o + i * x._s[0], x._o + j * x._s[0]
                x._d[p], x._d[q] = x._d[q], x._d[p]
            elif i != j:
                row = x[i].copy()
                x[i] = x[j]
                x[j] = row
def _poisson(g, lam: float) -> int:
    if lam == 0.0: return 0
    if lam < 10.0:
        least = __builtin_exp(-lam)
        k = 0
        prod = 1.0
        while True:
            prod *= g.next_float()
            if prod <= least: return k
            k += 1
    # transformed rejection (Hormann)
    root = __builtin_sqrt(lam)
    log_lam = __builtin_log(lam)
    b = 0.931 + 2.53 * root
    a = -0.059 + 0.02483 * b
    inverse = 1.1239 + 1.1328 / (b - 3.4)
    vr = 0.9277 - 3.6224 / (b - 2.0)
    while True:
        u = g.next_float() - 0.5
        v = g.next_float()
        us = 0.5 - __builtin_fabs(u)
        k = int(__builtin_floor((2.0 * a / us + b) * u + lam + 0.43))
        if us >= 0.07 and v <= vr: return k
        if k < 0 or (us < 0.013 and v > us): continue
        if __builtin_log(v) + __builtin_log(inverse) - __builtin_log(a / (us * us) + b) <= -lam + k * log_lam - __builtin_lgamma(float(k + 1)): return k
# Kachitvichyanukul and Schmeiser: a triangle, two parallelograms and two exponential tails above the distribution, p <= 0.5
def _btpe(g, n: int, r: float) -> int:
    q = 1.0 - r
    fm = n * r + r
    m = int(__builtin_floor(fm))
    nrq = n * r * q
    p1 = __builtin_floor(2.195 * __builtin_sqrt(nrq) - 4.6 * q) + 0.5
    xm = m + 0.5
    xl = xm - p1
    xr = xm + p1
    c = 0.134 + 20.5 / (15.3 + m)
    a = (fm - xl) / (fm - xl * r)
    left = a * (1.0 + a / 2.0)
    a = (xr - fm) / (xr * q)
    right = a * (1.0 + a / 2.0)
    p2 = p1 * (1.0 + 2.0 * c)
    p3 = p2 + c / left
    p4 = p3 + c / right
    while True:
        u = g.next_float() * p4
        v = g.next_float()
        if u <= p1: return int(__builtin_floor(xm - p1 * v + u))
        if u <= p2:
            x = xl + (u - p1) / c
            v = v * c + 1.0 - __builtin_fabs(m - x + 0.5) / p1
            if v > 1.0: continue
            y = int(__builtin_floor(x))
        elif v == 0.0: continue
        elif u <= p3:
            y = int(__builtin_floor(xl + __builtin_log(v) / left))
            if y < 0: continue
            v = v * (u - p2) * left
        else:
            y = int(__builtin_floor(xr - __builtin_log(v) / right))
            if y > n: continue
            v = v * (u - p3) * right
        k = abs(y - m)
        if k <= 20 or k >= nrq / 2.0 - 1.0:
            # the ratio of the probabilities of y and m, step by step
            s = r / q
            a = s * (n + 1)
            f = 1.0
            for i in range(m + 1, y + 1): f *= a / i - s
            for i in range(y + 1, m + 1): f /= a / i - s
            if v <= f: return y
            continue
        rho = (k / nrq) * ((k * (k / 3.0 + 0.625) + 0.16666666666666666) / nrq + 0.5)
        t = -k * k / (2.0 * nrq)
        w = __builtin_log(v) if v > 0.0 else -1e999
        if w < t - rho: return y
        if w > t + rho: continue
        x1, f1, z1, w1 = y + 1.0, m + 1.0, n + 1.0 - m, n - y + 1.0
        if w <= xm * __builtin_log(f1 / x1) + (n - m + 0.5) * __builtin_log(z1 / w1) + (y - m) * __builtin_log(w1 * r / (x1 * q)) + _stirling(f1) + _stirling(z1) + _stirling(x1) + _stirling(w1): return y
def _stirling(x: float) -> float:
    s = x * x
    return (13680.0 - (462.0 - (132.0 - (99.0 - 140.0 / s) / s) / s) / s) / x / 166320.0
def _binomial(g, n: int, p: float) -> int:
    if p == 0.0 or n == 0: return 0
    if p > 0.5: return n - _binomial(g, n, 1.0 - p)
    if p * n > 30.0: return _btpe(g, n, p)
    q = 1.0 - p
    start = __builtin_exp(n * __builtin_log(q))
    mean = n * p
    bound = min(float(n), mean + 10.0 * __builtin_sqrt(mean * q + 1.0))
    x = 0
    px = start
    u = g.next_float()
    while u > px:
        x += 1
        if x > bound:
            x = 0
            px = start
            u = g.next_float()
        else:
            u -= px
            px = (n - x + 1) * p * px / (x * q)
    return x

def default_rng(seed: int? = None) -> Generator:
    if seed is not None and seed < 0: raise ValueError("expected non-negative integer")
    return Generator(seed)

# ---------------------------------------------------------------- the shared generator

class RandomState(_Distributions):
    _mt: list[u32]
    _at: int
    _spare: float?
    _seed: int?
    def __init__(self, seed: int? = None):
        self._mt = []
        self._at = 624
        self._spare = None
        self._seed = seed
    def seed(self, seed: int? = None):
        if seed is not None and (seed < 0 or seed > 4294967295): raise ValueError("Seed must be between 0 and 2**32 - 1")
        x = u64(seed ?? cys_random_u64() & 0xFFFFFFFF)
        self._mt = [u32(0)] * 624
        for i in range(624):
            self._mt[i] = u32(x)
            x = 1812433253 *% (x ^ x >> 30) +% u64(i + 1) & 0xFFFFFFFF
        self._at = 624
        self._spare = None
    def _refill(self):
        if not self._mt: self.seed(self._seed)
        m = self._mt
        for i in range(624):
            y = m[i] & 0x80000000 | m[(i + 1) % 624] & 0x7FFFFFFF
            m[i] = m[(i + 397) % 624] ^ y >> 1 ^ (u32(0x9908B0DF) if y & 1 == 1 else u32(0))
        self._at = 0
    def next_u32(self) -> u64:
        if self._at >= 624: self._refill()
        y = self._mt[self._at]
        self._at += 1
        y ^= y >> 11
        y ^= y << 7 & 0x9D2C5680
        y ^= y << 15 & 0xEFC60000
        return u64(y ^ y >> 18)
    def next_u64(self) -> u64:
        a = self.next_u32()
        return a << 32 | self.next_u32()
    def next_float(self) -> float:
        a = float(self.next_u32() >> 5)
        return (a * 67108864.0 + float(self.next_u32() >> 6)) / 9007199254740992.0
    def _below(self, most: u64) -> u64:
        return _masked(self, most)
    def next_normal(self) -> float:
        v = self._spare
        if v is not None:
            self._spare = None
            return v
        while True:
            a = 2.0 * self.next_float() - 1.0
            b = 2.0 * self.next_float() - 1.0
            r = a * a + b * b
            if r < 1.0 and r != 0.0:
                f = __builtin_sqrt(-2.0 * __builtin_log(r) / r)
                self._spare = f * a
                return f * b
    def random_sample(self, size=None): return _sample(self, lambda g: g.next_float(), size)
    def random(self, size=None): return self.random_sample(size)
    def rand(self, d0=None, d1=None, d2=None, d3=None):
        if d0 is None: return self.next_float()
        else: return self.random_sample(_dims_of(d0, d1, d2, d3))
    def randn(self, d0=None, d1=None, d2=None, d3=None):
        if d0 is None: return self.next_normal()
        else: return self.standard_normal(_dims_of(d0, d1, d2, d3))
    def standard_normal(self, size=None): return _sample(self, lambda g: g.next_normal(), size)
    def next_exponential(self) -> float: return -__builtin_log(1.0 - self.next_float())
    def _old(self) -> bool: return True
    def _binomial_one(self, n: int, p: float) -> int: return _binomial(self, n, p)
    def _poisson_one(self, lam: float) -> int: return _poisson(self, lam)
    def bytes(self, length: int) -> list[u8]: return _random_bytes(self, length)
    def normal(self, loc=0.0, scale=1.0, size=None): return _drawn(self, lambda g, a, b: a + b * g.next_normal(), loc, _not_negative(scale, "scale"), size)
    def uniform(self, low=0.0, high=1.0, size=None): return _drawn(self, lambda g, a, b: a + _width(a, b) * g.next_float(), low, high, size)
    def standard_exponential(self, size=None): return _sample(self, lambda g: g.next_exponential(), size)
    def exponential(self, scale=1.0, size=None): return _drawn(self, lambda g, a, b: a * g.next_exponential(), _not_negative(scale, "scale"), 0.0, size)
    def randint(self, low: int, high: int? = None, size=None, dtype=None):
        a, b = (0, low) if high is None else (low, high)
        if a >= b: raise ValueError("high <= 0" if high is None else "low >= high")
        most = u64(b - a - 1)
        return _sample(self, lambda g: a + int(g._below(most)), size)
    def poisson(self, lam=1.0, size=None): return _drawn(self, lambda g, a, b: _poisson(g, a), _checked(lam, "lam < 0 or lam is NaN", lambda v: v >= 0.0), 0.0, size)
    def binomial(self, n, p, size=None): return _drawn(self, lambda g, a, b: _binomial(g, int(a), b), _checked(n, "n < 0", lambda v: v >= 0.0), _checked(p, "p < 0, p > 1 or p is NaN", lambda v: v >= 0.0 and v <= 1.0), size)
    def shuffle(self, x): _shuffle(x, lambda i: self._below(u64(i)))
    def permutation(self, x):
        if isinstance(x, int):
            a = arange(x)
            self.shuffle(a)
            return a
        else:
            a = asarray(x)
            s = a.shape
            if isinstance(s, tuple[int]):
                b = a.copy()
                self.shuffle(b)
                return b
            else: return a[self.permutation(s[0])]
    def choice(self, a, size=None, replace: bool = True, p=None):
        n = a if isinstance(a, int) else len(a)
        if n <= 0: raise ValueError("a must be greater than 0 unless no samples are taken" if isinstance(a, int) else "'a' cannot be empty unless no samples are taken")
        if p is None:
            if size is None: return _chosen(a, self.randint(0, n, size))
            elif replace: return _chosen(a, self.randint(0, n, size))
            else:
                k = count(dims(size))
                if k > n: raise ValueError("Cannot take a larger sample than population when 'replace=False'")
                return _chosen(a, fresh(self.permutation(n)._d[:k], dims(size)))
        else:
            q = flat_copy(as_type(0.0, asarray(p)))
            _check_p(q, n)
            if size is None: return _chosen(a, _by_weight(q, self.random_sample(size)))
            elif replace: return _chosen(a, _by_weight(q, self.random_sample(size)))
            else: return _chosen(a, fresh(_weighted_distinct(q, count(dims(size)), lambda: self.next_float()), dims(size)))
def _dims_of(d0, d1=None, d2=None, d3=None):
    if d1 is None: return d0
    elif d2 is None: return (d0, d1)
    elif d3 is None: return (d0, d1, d2)
    else: return (d0, d1, d2, d3)

_shared = RandomState()
def seed(seed: int? = None): _shared.seed(seed)
def rand(d0=None, d1=None, d2=None, d3=None): return _shared.rand(d0, d1, d2, d3)
def randn(d0=None, d1=None, d2=None, d3=None): return _shared.randn(d0, d1, d2, d3)
def random(size=None): return _shared.random_sample(size)
def random_sample(size=None): return _shared.random_sample(size)
def standard_normal(size=None): return _shared.standard_normal(size)
def normal(loc=0.0, scale=1.0, size=None): return _shared.normal(loc, scale, size)
def uniform(low=0.0, high=1.0, size=None): return _shared.uniform(low, high, size)
def exponential(scale=1.0, size=None): return _shared.exponential(scale, size)
def standard_exponential(size=None): return _shared.standard_exponential(size)
def randint(low: int, high: int? = None, size=None, dtype=None): return _shared.randint(low, high, size)
def random_integers(low: int, high: int? = None, size=None): return _shared.randint(1, low + 1, size) if high is None else _shared.randint(low, high + 1, size)
def poisson(lam=1.0, size=None): return _shared.poisson(lam, size)
def binomial(n, p, size=None): return _shared.binomial(n, p, size)
def shuffle(x): _shared.shuffle(x)
def permutation(x): return _shared.permutation(x)
def choice(a, size=None, replace: bool = True, p=None): return _shared.choice(a, size, replace, p)
def bytes(length: int) -> list[u8]: return _shared.bytes(length)
def sample(size=None): return _shared.random_sample(size)
def ranf(size=None): return _shared.random_sample(size)
def standard_gamma(shape, size=None): return _shared.standard_gamma(shape, size)
def gamma(shape, scale=1.0, size=None): return _shared.gamma(shape, scale, size)
def beta(a, b, size=None): return _shared.beta(a, b, size)
def chisquare(df, size=None): return _shared.chisquare(df, size)
def f(dfnum, dfden, size=None): return _shared.f(dfnum, dfden, size)
def standard_t(df, size=None): return _shared.standard_t(df, size)
def standard_cauchy(size=None): return _shared.standard_cauchy(size)
def pareto(a, size=None): return _shared.pareto(a, size)
def weibull(a, size=None): return _shared.weibull(a, size)
def power(a, size=None): return _shared.power(a, size)
def laplace(loc=0.0, scale=1.0, size=None): return _shared.laplace(loc, scale, size)
def gumbel(loc=0.0, scale=1.0, size=None): return _shared.gumbel(loc, scale, size)
def logistic(loc=0.0, scale=1.0, size=None): return _shared.logistic(loc, scale, size)
def rayleigh(scale=1.0, size=None): return _shared.rayleigh(scale, size)
def lognormal(mean=0.0, sigma=1.0, size=None): return _shared.lognormal(mean, sigma, size)
def triangular(left: float, mode: float, right: float, size=None): return _shared.triangular(left, mode, right, size)
def geometric(p, size=None): return _shared.geometric(p, size)
def negative_binomial(n, p, size=None): return _shared.negative_binomial(n, p, size)
def multinomial(n: int, pvals, size=None): return _shared.multinomial(n, pvals, size)
def dirichlet(alpha, size=None): return _shared.dirichlet(alpha, size)
def multivariate_normal(mean, cov, size=None): return _shared.multivariate_normal(mean, cov, size)
