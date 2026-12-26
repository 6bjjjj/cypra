# SLOW (cubic): the checker needs 0.2 s for an enum with 200 variants and a match with 200 cases, 1.1 s for 400, 19 s for 1000 (this file).
# Also quadratic: long attribute/method chains, x.a.a.a... with 1000 links 1 s, 4000 links 20 s (check); 'assert' lines: source_line() scans the file each time.
enum E:
    V0(a: int)
    V1(a: int)
    V2(a: int)
    V3(a: int)
    V4(a: int)
    V5(a: int)
    V6(a: int)
    V7(a: int)
    V8(a: int)
    V9(a: int)
    V10(a: int)
    V11(a: int)
    V12(a: int)
    V13(a: int)
    V14(a: int)
    V15(a: int)
    V16(a: int)
    V17(a: int)
    V18(a: int)
    V19(a: int)
    V20(a: int)
    V21(a: int)
    V22(a: int)
    V23(a: int)
    V24(a: int)
    V25(a: int)
    V26(a: int)
    V27(a: int)
    V28(a: int)
    V29(a: int)
    V30(a: int)
    V31(a: int)
    V32(a: int)
    V33(a: int)
    V34(a: int)
    V35(a: int)
    V36(a: int)
    V37(a: int)
    V38(a: int)
    V39(a: int)
    V40(a: int)
    V41(a: int)
    V42(a: int)
    V43(a: int)
    V44(a: int)
    V45(a: int)
    V46(a: int)
    V47(a: int)
    V48(a: int)
    V49(a: int)
    V50(a: int)
    V51(a: int)
    V52(a: int)
    V53(a: int)
    V54(a: int)
    V55(a: int)
    V56(a: int)
    V57(a: int)
    V58(a: int)
    V59(a: int)
    V60(a: int)
    V61(a: int)
    V62(a: int)
    V63(a: int)
    V64(a: int)
    V65(a: int)
    V66(a: int)
    V67(a: int)
    V68(a: int)
    V69(a: int)
    V70(a: int)
    V71(a: int)
    V72(a: int)
    V73(a: int)
    V74(a: int)
    V75(a: int)
    V76(a: int)
    V77(a: int)
    V78(a: int)
    V79(a: int)
    V80(a: int)
    V81(a: int)
    V82(a: int)
    V83(a: int)
    V84(a: int)
    V85(a: int)
    V86(a: int)
    V87(a: int)
    V88(a: int)
    V89(a: int)
    V90(a: int)
    V91(a: int)
    V92(a: int)
    V93(a: int)
    V94(a: int)
    V95(a: int)
    V96(a: int)
    V97(a: int)
    V98(a: int)
    V99(a: int)
    V100(a: int)
    V101(a: int)
    V102(a: int)
    V103(a: int)
    V104(a: int)
    V105(a: int)
    V106(a: int)
    V107(a: int)
    V108(a: int)
    V109(a: int)
    V110(a: int)
    V111(a: int)
    V112(a: int)
    V113(a: int)
    V114(a: int)
    V115(a: int)
    V116(a: int)
    V117(a: int)
    V118(a: int)
    V119(a: int)
    V120(a: int)
    V121(a: int)
    V122(a: int)
    V123(a: int)
    V124(a: int)
    V125(a: int)
    V126(a: int)
    V127(a: int)
    V128(a: int)
    V129(a: int)
    V130(a: int)
    V131(a: int)
    V132(a: int)
    V133(a: int)
    V134(a: int)
    V135(a: int)
    V136(a: int)
    V137(a: int)
    V138(a: int)
    V139(a: int)
    V140(a: int)
    V141(a: int)
    V142(a: int)
    V143(a: int)
    V144(a: int)
    V145(a: int)
    V146(a: int)
    V147(a: int)
    V148(a: int)
    V149(a: int)
    V150(a: int)
    V151(a: int)
    V152(a: int)
    V153(a: int)
    V154(a: int)
    V155(a: int)
    V156(a: int)
    V157(a: int)
    V158(a: int)
    V159(a: int)
    V160(a: int)
    V161(a: int)
    V162(a: int)
    V163(a: int)
    V164(a: int)
    V165(a: int)
    V166(a: int)
    V167(a: int)
    V168(a: int)
    V169(a: int)
    V170(a: int)
    V171(a: int)
    V172(a: int)
    V173(a: int)
    V174(a: int)
    V175(a: int)
    V176(a: int)
    V177(a: int)
    V178(a: int)
    V179(a: int)
    V180(a: int)
    V181(a: int)
    V182(a: int)
    V183(a: int)
    V184(a: int)
    V185(a: int)
    V186(a: int)
    V187(a: int)
    V188(a: int)
    V189(a: int)
    V190(a: int)
    V191(a: int)
    V192(a: int)
    V193(a: int)
    V194(a: int)
    V195(a: int)
    V196(a: int)
    V197(a: int)
    V198(a: int)
    V199(a: int)
    V200(a: int)
    V201(a: int)
    V202(a: int)
    V203(a: int)
    V204(a: int)
    V205(a: int)
    V206(a: int)
    V207(a: int)
    V208(a: int)
    V209(a: int)
    V210(a: int)
    V211(a: int)
    V212(a: int)
    V213(a: int)
    V214(a: int)
    V215(a: int)
    V216(a: int)
    V217(a: int)
    V218(a: int)
    V219(a: int)
    V220(a: int)
    V221(a: int)
    V222(a: int)
    V223(a: int)
    V224(a: int)
    V225(a: int)
    V226(a: int)
    V227(a: int)
    V228(a: int)
    V229(a: int)
    V230(a: int)
    V231(a: int)
    V232(a: int)
    V233(a: int)
    V234(a: int)
    V235(a: int)
    V236(a: int)
    V237(a: int)
    V238(a: int)
    V239(a: int)
    V240(a: int)
    V241(a: int)
    V242(a: int)
    V243(a: int)
    V244(a: int)
    V245(a: int)
    V246(a: int)
    V247(a: int)
    V248(a: int)
    V249(a: int)
    V250(a: int)
    V251(a: int)
    V252(a: int)
    V253(a: int)
    V254(a: int)
    V255(a: int)
    V256(a: int)
    V257(a: int)
    V258(a: int)
    V259(a: int)
    V260(a: int)
    V261(a: int)
    V262(a: int)
    V263(a: int)
    V264(a: int)
    V265(a: int)
    V266(a: int)
    V267(a: int)
    V268(a: int)
    V269(a: int)
    V270(a: int)
    V271(a: int)
    V272(a: int)
    V273(a: int)
    V274(a: int)
    V275(a: int)
    V276(a: int)
    V277(a: int)
    V278(a: int)
    V279(a: int)
    V280(a: int)
    V281(a: int)
    V282(a: int)
    V283(a: int)
    V284(a: int)
    V285(a: int)
    V286(a: int)
    V287(a: int)
    V288(a: int)
    V289(a: int)
    V290(a: int)
    V291(a: int)
    V292(a: int)
    V293(a: int)
    V294(a: int)
    V295(a: int)
    V296(a: int)
    V297(a: int)
    V298(a: int)
    V299(a: int)
    V300(a: int)
    V301(a: int)
    V302(a: int)
    V303(a: int)
    V304(a: int)
    V305(a: int)
    V306(a: int)
    V307(a: int)
    V308(a: int)
    V309(a: int)
    V310(a: int)
    V311(a: int)
    V312(a: int)
    V313(a: int)
    V314(a: int)
    V315(a: int)
    V316(a: int)
    V317(a: int)
    V318(a: int)
    V319(a: int)
    V320(a: int)
    V321(a: int)
    V322(a: int)
    V323(a: int)
    V324(a: int)
    V325(a: int)
    V326(a: int)
    V327(a: int)
    V328(a: int)
    V329(a: int)
    V330(a: int)
    V331(a: int)
    V332(a: int)
    V333(a: int)
    V334(a: int)
    V335(a: int)
    V336(a: int)
    V337(a: int)
    V338(a: int)
    V339(a: int)
    V340(a: int)
    V341(a: int)
    V342(a: int)
    V343(a: int)
    V344(a: int)
    V345(a: int)
    V346(a: int)
    V347(a: int)
    V348(a: int)
    V349(a: int)
    V350(a: int)
    V351(a: int)
    V352(a: int)
    V353(a: int)
    V354(a: int)
    V355(a: int)
    V356(a: int)
    V357(a: int)
    V358(a: int)
    V359(a: int)
    V360(a: int)
    V361(a: int)
    V362(a: int)
    V363(a: int)
    V364(a: int)
    V365(a: int)
    V366(a: int)
    V367(a: int)
    V368(a: int)
    V369(a: int)
    V370(a: int)
    V371(a: int)
    V372(a: int)
    V373(a: int)
    V374(a: int)
    V375(a: int)
    V376(a: int)
    V377(a: int)
    V378(a: int)
    V379(a: int)
    V380(a: int)
    V381(a: int)
    V382(a: int)
    V383(a: int)
    V384(a: int)
    V385(a: int)
    V386(a: int)
    V387(a: int)
    V388(a: int)
    V389(a: int)
    V390(a: int)
    V391(a: int)
    V392(a: int)
    V393(a: int)
    V394(a: int)
    V395(a: int)
    V396(a: int)
    V397(a: int)
    V398(a: int)
    V399(a: int)
    V400(a: int)
    V401(a: int)
    V402(a: int)
    V403(a: int)
    V404(a: int)
    V405(a: int)
    V406(a: int)
    V407(a: int)
    V408(a: int)
    V409(a: int)
    V410(a: int)
    V411(a: int)
    V412(a: int)
    V413(a: int)
    V414(a: int)
    V415(a: int)
    V416(a: int)
    V417(a: int)
    V418(a: int)
    V419(a: int)
    V420(a: int)
    V421(a: int)
    V422(a: int)
    V423(a: int)
    V424(a: int)
    V425(a: int)
    V426(a: int)
    V427(a: int)
    V428(a: int)
    V429(a: int)
    V430(a: int)
    V431(a: int)
    V432(a: int)
    V433(a: int)
    V434(a: int)
    V435(a: int)
    V436(a: int)
    V437(a: int)
    V438(a: int)
    V439(a: int)
    V440(a: int)
    V441(a: int)
    V442(a: int)
    V443(a: int)
    V444(a: int)
    V445(a: int)
    V446(a: int)
    V447(a: int)
    V448(a: int)
    V449(a: int)
    V450(a: int)
    V451(a: int)
    V452(a: int)
    V453(a: int)
    V454(a: int)
    V455(a: int)
    V456(a: int)
    V457(a: int)
    V458(a: int)
    V459(a: int)
    V460(a: int)
    V461(a: int)
    V462(a: int)
    V463(a: int)
    V464(a: int)
    V465(a: int)
    V466(a: int)
    V467(a: int)
    V468(a: int)
    V469(a: int)
    V470(a: int)
    V471(a: int)
    V472(a: int)
    V473(a: int)
    V474(a: int)
    V475(a: int)
    V476(a: int)
    V477(a: int)
    V478(a: int)
    V479(a: int)
    V480(a: int)
    V481(a: int)
    V482(a: int)
    V483(a: int)
    V484(a: int)
    V485(a: int)
    V486(a: int)
    V487(a: int)
    V488(a: int)
    V489(a: int)
    V490(a: int)
    V491(a: int)
    V492(a: int)
    V493(a: int)
    V494(a: int)
    V495(a: int)
    V496(a: int)
    V497(a: int)
    V498(a: int)
    V499(a: int)
    V500(a: int)
    V501(a: int)
    V502(a: int)
    V503(a: int)
    V504(a: int)
    V505(a: int)
    V506(a: int)
    V507(a: int)
    V508(a: int)
    V509(a: int)
    V510(a: int)
    V511(a: int)
    V512(a: int)
    V513(a: int)
    V514(a: int)
    V515(a: int)
    V516(a: int)
    V517(a: int)
    V518(a: int)
    V519(a: int)
    V520(a: int)
    V521(a: int)
    V522(a: int)
    V523(a: int)
    V524(a: int)
    V525(a: int)
    V526(a: int)
    V527(a: int)
    V528(a: int)
    V529(a: int)
    V530(a: int)
    V531(a: int)
    V532(a: int)
    V533(a: int)
    V534(a: int)
    V535(a: int)
    V536(a: int)
    V537(a: int)
    V538(a: int)
    V539(a: int)
    V540(a: int)
    V541(a: int)
    V542(a: int)
    V543(a: int)
    V544(a: int)
    V545(a: int)
    V546(a: int)
    V547(a: int)
    V548(a: int)
    V549(a: int)
    V550(a: int)
    V551(a: int)
    V552(a: int)
    V553(a: int)
    V554(a: int)
    V555(a: int)
    V556(a: int)
    V557(a: int)
    V558(a: int)
    V559(a: int)
    V560(a: int)
    V561(a: int)
    V562(a: int)
    V563(a: int)
    V564(a: int)
    V565(a: int)
    V566(a: int)
    V567(a: int)
    V568(a: int)
    V569(a: int)
    V570(a: int)
    V571(a: int)
    V572(a: int)
    V573(a: int)
    V574(a: int)
    V575(a: int)
    V576(a: int)
    V577(a: int)
    V578(a: int)
    V579(a: int)
    V580(a: int)
    V581(a: int)
    V582(a: int)
    V583(a: int)
    V584(a: int)
    V585(a: int)
    V586(a: int)
    V587(a: int)
    V588(a: int)
    V589(a: int)
    V590(a: int)
    V591(a: int)
    V592(a: int)
    V593(a: int)
    V594(a: int)
    V595(a: int)
    V596(a: int)
    V597(a: int)
    V598(a: int)
    V599(a: int)
    V600(a: int)
    V601(a: int)
    V602(a: int)
    V603(a: int)
    V604(a: int)
    V605(a: int)
    V606(a: int)
    V607(a: int)
    V608(a: int)
    V609(a: int)
    V610(a: int)
    V611(a: int)
    V612(a: int)
    V613(a: int)
    V614(a: int)
    V615(a: int)
    V616(a: int)
    V617(a: int)
    V618(a: int)
    V619(a: int)
    V620(a: int)
    V621(a: int)
    V622(a: int)
    V623(a: int)
    V624(a: int)
    V625(a: int)
    V626(a: int)
    V627(a: int)
    V628(a: int)
    V629(a: int)
    V630(a: int)
    V631(a: int)
    V632(a: int)
    V633(a: int)
    V634(a: int)
    V635(a: int)
    V636(a: int)
    V637(a: int)
    V638(a: int)
    V639(a: int)
    V640(a: int)
    V641(a: int)
    V642(a: int)
    V643(a: int)
    V644(a: int)
    V645(a: int)
    V646(a: int)
    V647(a: int)
    V648(a: int)
    V649(a: int)
    V650(a: int)
    V651(a: int)
    V652(a: int)
    V653(a: int)
    V654(a: int)
    V655(a: int)
    V656(a: int)
    V657(a: int)
    V658(a: int)
    V659(a: int)
    V660(a: int)
    V661(a: int)
    V662(a: int)
    V663(a: int)
    V664(a: int)
    V665(a: int)
    V666(a: int)
    V667(a: int)
    V668(a: int)
    V669(a: int)
    V670(a: int)
    V671(a: int)
    V672(a: int)
    V673(a: int)
    V674(a: int)
    V675(a: int)
    V676(a: int)
    V677(a: int)
    V678(a: int)
    V679(a: int)
    V680(a: int)
    V681(a: int)
    V682(a: int)
    V683(a: int)
    V684(a: int)
    V685(a: int)
    V686(a: int)
    V687(a: int)
    V688(a: int)
    V689(a: int)
    V690(a: int)
    V691(a: int)
    V692(a: int)
    V693(a: int)
    V694(a: int)
    V695(a: int)
    V696(a: int)
    V697(a: int)
    V698(a: int)
    V699(a: int)
    V700(a: int)
    V701(a: int)
    V702(a: int)
    V703(a: int)
    V704(a: int)
    V705(a: int)
    V706(a: int)
    V707(a: int)
    V708(a: int)
    V709(a: int)
    V710(a: int)
    V711(a: int)
    V712(a: int)
    V713(a: int)
    V714(a: int)
    V715(a: int)
    V716(a: int)
    V717(a: int)
    V718(a: int)
    V719(a: int)
    V720(a: int)
    V721(a: int)
    V722(a: int)
    V723(a: int)
    V724(a: int)
    V725(a: int)
    V726(a: int)
    V727(a: int)
    V728(a: int)
    V729(a: int)
    V730(a: int)
    V731(a: int)
    V732(a: int)
    V733(a: int)
    V734(a: int)
    V735(a: int)
    V736(a: int)
    V737(a: int)
    V738(a: int)
    V739(a: int)
    V740(a: int)
    V741(a: int)
    V742(a: int)
    V743(a: int)
    V744(a: int)
    V745(a: int)
    V746(a: int)
    V747(a: int)
    V748(a: int)
    V749(a: int)
    V750(a: int)
    V751(a: int)
    V752(a: int)
    V753(a: int)
    V754(a: int)
    V755(a: int)
    V756(a: int)
    V757(a: int)
    V758(a: int)
    V759(a: int)
    V760(a: int)
    V761(a: int)
    V762(a: int)
    V763(a: int)
    V764(a: int)
    V765(a: int)
    V766(a: int)
    V767(a: int)
    V768(a: int)
    V769(a: int)
    V770(a: int)
    V771(a: int)
    V772(a: int)
    V773(a: int)
    V774(a: int)
    V775(a: int)
    V776(a: int)
    V777(a: int)
    V778(a: int)
    V779(a: int)
    V780(a: int)
    V781(a: int)
    V782(a: int)
    V783(a: int)
    V784(a: int)
    V785(a: int)
    V786(a: int)
    V787(a: int)
    V788(a: int)
    V789(a: int)
    V790(a: int)
    V791(a: int)
    V792(a: int)
    V793(a: int)
    V794(a: int)
    V795(a: int)
    V796(a: int)
    V797(a: int)
    V798(a: int)
    V799(a: int)
    V800(a: int)
    V801(a: int)
    V802(a: int)
    V803(a: int)
    V804(a: int)
    V805(a: int)
    V806(a: int)
    V807(a: int)
    V808(a: int)
    V809(a: int)
    V810(a: int)
    V811(a: int)
    V812(a: int)
    V813(a: int)
    V814(a: int)
    V815(a: int)
    V816(a: int)
    V817(a: int)
    V818(a: int)
    V819(a: int)
    V820(a: int)
    V821(a: int)
    V822(a: int)
    V823(a: int)
    V824(a: int)
    V825(a: int)
    V826(a: int)
    V827(a: int)
    V828(a: int)
    V829(a: int)
    V830(a: int)
    V831(a: int)
    V832(a: int)
    V833(a: int)
    V834(a: int)
    V835(a: int)
    V836(a: int)
    V837(a: int)
    V838(a: int)
    V839(a: int)
    V840(a: int)
    V841(a: int)
    V842(a: int)
    V843(a: int)
    V844(a: int)
    V845(a: int)
    V846(a: int)
    V847(a: int)
    V848(a: int)
    V849(a: int)
    V850(a: int)
    V851(a: int)
    V852(a: int)
    V853(a: int)
    V854(a: int)
    V855(a: int)
    V856(a: int)
    V857(a: int)
    V858(a: int)
    V859(a: int)
    V860(a: int)
    V861(a: int)
    V862(a: int)
    V863(a: int)
    V864(a: int)
    V865(a: int)
    V866(a: int)
    V867(a: int)
    V868(a: int)
    V869(a: int)
    V870(a: int)
    V871(a: int)
    V872(a: int)
    V873(a: int)
    V874(a: int)
    V875(a: int)
    V876(a: int)
    V877(a: int)
    V878(a: int)
    V879(a: int)
    V880(a: int)
    V881(a: int)
    V882(a: int)
    V883(a: int)
    V884(a: int)
    V885(a: int)
    V886(a: int)
    V887(a: int)
    V888(a: int)
    V889(a: int)
    V890(a: int)
    V891(a: int)
    V892(a: int)
    V893(a: int)
    V894(a: int)
    V895(a: int)
    V896(a: int)
    V897(a: int)
    V898(a: int)
    V899(a: int)
    V900(a: int)
    V901(a: int)
    V902(a: int)
    V903(a: int)
    V904(a: int)
    V905(a: int)
    V906(a: int)
    V907(a: int)
    V908(a: int)
    V909(a: int)
    V910(a: int)
    V911(a: int)
    V912(a: int)
    V913(a: int)
    V914(a: int)
    V915(a: int)
    V916(a: int)
    V917(a: int)
    V918(a: int)
    V919(a: int)
    V920(a: int)
    V921(a: int)
    V922(a: int)
    V923(a: int)
    V924(a: int)
    V925(a: int)
    V926(a: int)
    V927(a: int)
    V928(a: int)
    V929(a: int)
    V930(a: int)
    V931(a: int)
    V932(a: int)
    V933(a: int)
    V934(a: int)
    V935(a: int)
    V936(a: int)
    V937(a: int)
    V938(a: int)
    V939(a: int)
    V940(a: int)
    V941(a: int)
    V942(a: int)
    V943(a: int)
    V944(a: int)
    V945(a: int)
    V946(a: int)
    V947(a: int)
    V948(a: int)
    V949(a: int)
    V950(a: int)
    V951(a: int)
    V952(a: int)
    V953(a: int)
    V954(a: int)
    V955(a: int)
    V956(a: int)
    V957(a: int)
    V958(a: int)
    V959(a: int)
    V960(a: int)
    V961(a: int)
    V962(a: int)
    V963(a: int)
    V964(a: int)
    V965(a: int)
    V966(a: int)
    V967(a: int)
    V968(a: int)
    V969(a: int)
    V970(a: int)
    V971(a: int)
    V972(a: int)
    V973(a: int)
    V974(a: int)
    V975(a: int)
    V976(a: int)
    V977(a: int)
    V978(a: int)
    V979(a: int)
    V980(a: int)
    V981(a: int)
    V982(a: int)
    V983(a: int)
    V984(a: int)
    V985(a: int)
    V986(a: int)
    V987(a: int)
    V988(a: int)
    V989(a: int)
    V990(a: int)
    V991(a: int)
    V992(a: int)
    V993(a: int)
    V994(a: int)
    V995(a: int)
    V996(a: int)
    V997(a: int)
    V998(a: int)
    V999(a: int)
def f(x: E) -> int:
    match x:
        case V0(a): return a + 0
        case V1(a): return a + 1
        case V2(a): return a + 2
        case V3(a): return a + 3
        case V4(a): return a + 4
        case V5(a): return a + 5
        case V6(a): return a + 6
        case V7(a): return a + 7
        case V8(a): return a + 8
        case V9(a): return a + 9
        case V10(a): return a + 10
        case V11(a): return a + 11
        case V12(a): return a + 12
        case V13(a): return a + 13
        case V14(a): return a + 14
        case V15(a): return a + 15
        case V16(a): return a + 16
        case V17(a): return a + 17
        case V18(a): return a + 18
        case V19(a): return a + 19
        case V20(a): return a + 20
        case V21(a): return a + 21
        case V22(a): return a + 22
        case V23(a): return a + 23
        case V24(a): return a + 24
        case V25(a): return a + 25
        case V26(a): return a + 26
        case V27(a): return a + 27
        case V28(a): return a + 28
        case V29(a): return a + 29
        case V30(a): return a + 30
        case V31(a): return a + 31
        case V32(a): return a + 32
        case V33(a): return a + 33
        case V34(a): return a + 34
        case V35(a): return a + 35
        case V36(a): return a + 36
        case V37(a): return a + 37
        case V38(a): return a + 38
        case V39(a): return a + 39
        case V40(a): return a + 40
        case V41(a): return a + 41
        case V42(a): return a + 42
        case V43(a): return a + 43
        case V44(a): return a + 44
        case V45(a): return a + 45
        case V46(a): return a + 46
        case V47(a): return a + 47
        case V48(a): return a + 48
        case V49(a): return a + 49
        case V50(a): return a + 50
        case V51(a): return a + 51
        case V52(a): return a + 52
        case V53(a): return a + 53
        case V54(a): return a + 54
        case V55(a): return a + 55
        case V56(a): return a + 56
        case V57(a): return a + 57
        case V58(a): return a + 58
        case V59(a): return a + 59
        case V60(a): return a + 60
        case V61(a): return a + 61
        case V62(a): return a + 62
        case V63(a): return a + 63
        case V64(a): return a + 64
        case V65(a): return a + 65
        case V66(a): return a + 66
        case V67(a): return a + 67
        case V68(a): return a + 68
        case V69(a): return a + 69
        case V70(a): return a + 70
        case V71(a): return a + 71
        case V72(a): return a + 72
        case V73(a): return a + 73
        case V74(a): return a + 74
        case V75(a): return a + 75
        case V76(a): return a + 76
        case V77(a): return a + 77
        case V78(a): return a + 78
        case V79(a): return a + 79
        case V80(a): return a + 80
        case V81(a): return a + 81
        case V82(a): return a + 82
        case V83(a): return a + 83
        case V84(a): return a + 84
        case V85(a): return a + 85
        case V86(a): return a + 86
        case V87(a): return a + 87
        case V88(a): return a + 88
        case V89(a): return a + 89
        case V90(a): return a + 90
        case V91(a): return a + 91
        case V92(a): return a + 92
        case V93(a): return a + 93
        case V94(a): return a + 94
        case V95(a): return a + 95
        case V96(a): return a + 96
        case V97(a): return a + 97
        case V98(a): return a + 98
        case V99(a): return a + 99
        case V100(a): return a + 100
        case V101(a): return a + 101
        case V102(a): return a + 102
        case V103(a): return a + 103
        case V104(a): return a + 104
        case V105(a): return a + 105
        case V106(a): return a + 106
        case V107(a): return a + 107
        case V108(a): return a + 108
        case V109(a): return a + 109
        case V110(a): return a + 110
        case V111(a): return a + 111
        case V112(a): return a + 112
        case V113(a): return a + 113
        case V114(a): return a + 114
        case V115(a): return a + 115
        case V116(a): return a + 116
        case V117(a): return a + 117
        case V118(a): return a + 118
        case V119(a): return a + 119
        case V120(a): return a + 120
        case V121(a): return a + 121
        case V122(a): return a + 122
        case V123(a): return a + 123
        case V124(a): return a + 124
        case V125(a): return a + 125
        case V126(a): return a + 126
        case V127(a): return a + 127
        case V128(a): return a + 128
        case V129(a): return a + 129
        case V130(a): return a + 130
        case V131(a): return a + 131
        case V132(a): return a + 132
        case V133(a): return a + 133
        case V134(a): return a + 134
        case V135(a): return a + 135
        case V136(a): return a + 136
        case V137(a): return a + 137
        case V138(a): return a + 138
        case V139(a): return a + 139
        case V140(a): return a + 140
        case V141(a): return a + 141
        case V142(a): return a + 142
        case V143(a): return a + 143
        case V144(a): return a + 144
        case V145(a): return a + 145
        case V146(a): return a + 146
        case V147(a): return a + 147
        case V148(a): return a + 148
        case V149(a): return a + 149
        case V150(a): return a + 150
        case V151(a): return a + 151
        case V152(a): return a + 152
        case V153(a): return a + 153
        case V154(a): return a + 154
        case V155(a): return a + 155
        case V156(a): return a + 156
        case V157(a): return a + 157
        case V158(a): return a + 158
        case V159(a): return a + 159
        case V160(a): return a + 160
        case V161(a): return a + 161
        case V162(a): return a + 162
        case V163(a): return a + 163
        case V164(a): return a + 164
        case V165(a): return a + 165
        case V166(a): return a + 166
        case V167(a): return a + 167
        case V168(a): return a + 168
        case V169(a): return a + 169
        case V170(a): return a + 170
        case V171(a): return a + 171
        case V172(a): return a + 172
        case V173(a): return a + 173
        case V174(a): return a + 174
        case V175(a): return a + 175
        case V176(a): return a + 176
        case V177(a): return a + 177
        case V178(a): return a + 178
        case V179(a): return a + 179
        case V180(a): return a + 180
        case V181(a): return a + 181
        case V182(a): return a + 182
        case V183(a): return a + 183
        case V184(a): return a + 184
        case V185(a): return a + 185
        case V186(a): return a + 186
        case V187(a): return a + 187
        case V188(a): return a + 188
        case V189(a): return a + 189
        case V190(a): return a + 190
        case V191(a): return a + 191
        case V192(a): return a + 192
        case V193(a): return a + 193
        case V194(a): return a + 194
        case V195(a): return a + 195
        case V196(a): return a + 196
        case V197(a): return a + 197
        case V198(a): return a + 198
        case V199(a): return a + 199
        case V200(a): return a + 200
        case V201(a): return a + 201
        case V202(a): return a + 202
        case V203(a): return a + 203
        case V204(a): return a + 204
        case V205(a): return a + 205
        case V206(a): return a + 206
        case V207(a): return a + 207
        case V208(a): return a + 208
        case V209(a): return a + 209
        case V210(a): return a + 210
        case V211(a): return a + 211
        case V212(a): return a + 212
        case V213(a): return a + 213
        case V214(a): return a + 214
        case V215(a): return a + 215
        case V216(a): return a + 216
        case V217(a): return a + 217
        case V218(a): return a + 218
        case V219(a): return a + 219
        case V220(a): return a + 220
        case V221(a): return a + 221
        case V222(a): return a + 222
        case V223(a): return a + 223
        case V224(a): return a + 224
        case V225(a): return a + 225
        case V226(a): return a + 226
        case V227(a): return a + 227
        case V228(a): return a + 228
        case V229(a): return a + 229
        case V230(a): return a + 230
        case V231(a): return a + 231
        case V232(a): return a + 232
        case V233(a): return a + 233
        case V234(a): return a + 234
        case V235(a): return a + 235
        case V236(a): return a + 236
        case V237(a): return a + 237
        case V238(a): return a + 238
        case V239(a): return a + 239
        case V240(a): return a + 240
        case V241(a): return a + 241
        case V242(a): return a + 242
        case V243(a): return a + 243
        case V244(a): return a + 244
        case V245(a): return a + 245
        case V246(a): return a + 246
        case V247(a): return a + 247
        case V248(a): return a + 248
        case V249(a): return a + 249
        case V250(a): return a + 250
        case V251(a): return a + 251
        case V252(a): return a + 252
        case V253(a): return a + 253
        case V254(a): return a + 254
        case V255(a): return a + 255
        case V256(a): return a + 256
        case V257(a): return a + 257
        case V258(a): return a + 258
        case V259(a): return a + 259
        case V260(a): return a + 260
        case V261(a): return a + 261
        case V262(a): return a + 262
        case V263(a): return a + 263
        case V264(a): return a + 264
        case V265(a): return a + 265
        case V266(a): return a + 266
        case V267(a): return a + 267
        case V268(a): return a + 268
        case V269(a): return a + 269
        case V270(a): return a + 270
        case V271(a): return a + 271
        case V272(a): return a + 272
        case V273(a): return a + 273
        case V274(a): return a + 274
        case V275(a): return a + 275
        case V276(a): return a + 276
        case V277(a): return a + 277
        case V278(a): return a + 278
        case V279(a): return a + 279
        case V280(a): return a + 280
        case V281(a): return a + 281
        case V282(a): return a + 282
        case V283(a): return a + 283
        case V284(a): return a + 284
        case V285(a): return a + 285
        case V286(a): return a + 286
        case V287(a): return a + 287
        case V288(a): return a + 288
        case V289(a): return a + 289
        case V290(a): return a + 290
        case V291(a): return a + 291
        case V292(a): return a + 292
        case V293(a): return a + 293
        case V294(a): return a + 294
        case V295(a): return a + 295
        case V296(a): return a + 296
        case V297(a): return a + 297
        case V298(a): return a + 298
        case V299(a): return a + 299
        case V300(a): return a + 300
        case V301(a): return a + 301
        case V302(a): return a + 302
        case V303(a): return a + 303
        case V304(a): return a + 304
        case V305(a): return a + 305
        case V306(a): return a + 306
        case V307(a): return a + 307
        case V308(a): return a + 308
        case V309(a): return a + 309
        case V310(a): return a + 310
        case V311(a): return a + 311
        case V312(a): return a + 312
        case V313(a): return a + 313
        case V314(a): return a + 314
        case V315(a): return a + 315
        case V316(a): return a + 316
        case V317(a): return a + 317
        case V318(a): return a + 318
        case V319(a): return a + 319
        case V320(a): return a + 320
        case V321(a): return a + 321
        case V322(a): return a + 322
        case V323(a): return a + 323
        case V324(a): return a + 324
        case V325(a): return a + 325
        case V326(a): return a + 326
        case V327(a): return a + 327
        case V328(a): return a + 328
        case V329(a): return a + 329
        case V330(a): return a + 330
        case V331(a): return a + 331
        case V332(a): return a + 332
        case V333(a): return a + 333
        case V334(a): return a + 334
        case V335(a): return a + 335
        case V336(a): return a + 336
        case V337(a): return a + 337
        case V338(a): return a + 338
        case V339(a): return a + 339
        case V340(a): return a + 340
        case V341(a): return a + 341
        case V342(a): return a + 342
        case V343(a): return a + 343
        case V344(a): return a + 344
        case V345(a): return a + 345
        case V346(a): return a + 346
        case V347(a): return a + 347
        case V348(a): return a + 348
        case V349(a): return a + 349
        case V350(a): return a + 350
        case V351(a): return a + 351
        case V352(a): return a + 352
        case V353(a): return a + 353
        case V354(a): return a + 354
        case V355(a): return a + 355
        case V356(a): return a + 356
        case V357(a): return a + 357
        case V358(a): return a + 358
        case V359(a): return a + 359
        case V360(a): return a + 360
        case V361(a): return a + 361
        case V362(a): return a + 362
        case V363(a): return a + 363
        case V364(a): return a + 364
        case V365(a): return a + 365
        case V366(a): return a + 366
        case V367(a): return a + 367
        case V368(a): return a + 368
        case V369(a): return a + 369
        case V370(a): return a + 370
        case V371(a): return a + 371
        case V372(a): return a + 372
        case V373(a): return a + 373
        case V374(a): return a + 374
        case V375(a): return a + 375
        case V376(a): return a + 376
        case V377(a): return a + 377
        case V378(a): return a + 378
        case V379(a): return a + 379
        case V380(a): return a + 380
        case V381(a): return a + 381
        case V382(a): return a + 382
        case V383(a): return a + 383
        case V384(a): return a + 384
        case V385(a): return a + 385
        case V386(a): return a + 386
        case V387(a): return a + 387
        case V388(a): return a + 388
        case V389(a): return a + 389
        case V390(a): return a + 390
        case V391(a): return a + 391
        case V392(a): return a + 392
        case V393(a): return a + 393
        case V394(a): return a + 394
        case V395(a): return a + 395
        case V396(a): return a + 396
        case V397(a): return a + 397
        case V398(a): return a + 398
        case V399(a): return a + 399
        case V400(a): return a + 400
        case V401(a): return a + 401
        case V402(a): return a + 402
        case V403(a): return a + 403
        case V404(a): return a + 404
        case V405(a): return a + 405
        case V406(a): return a + 406
        case V407(a): return a + 407
        case V408(a): return a + 408
        case V409(a): return a + 409
        case V410(a): return a + 410
        case V411(a): return a + 411
        case V412(a): return a + 412
        case V413(a): return a + 413
        case V414(a): return a + 414
        case V415(a): return a + 415
        case V416(a): return a + 416
        case V417(a): return a + 417
        case V418(a): return a + 418
        case V419(a): return a + 419
        case V420(a): return a + 420
        case V421(a): return a + 421
        case V422(a): return a + 422
        case V423(a): return a + 423
        case V424(a): return a + 424
        case V425(a): return a + 425
        case V426(a): return a + 426
        case V427(a): return a + 427
        case V428(a): return a + 428
        case V429(a): return a + 429
        case V430(a): return a + 430
        case V431(a): return a + 431
        case V432(a): return a + 432
        case V433(a): return a + 433
        case V434(a): return a + 434
        case V435(a): return a + 435
        case V436(a): return a + 436
        case V437(a): return a + 437
        case V438(a): return a + 438
        case V439(a): return a + 439
        case V440(a): return a + 440
        case V441(a): return a + 441
        case V442(a): return a + 442
        case V443(a): return a + 443
        case V444(a): return a + 444
        case V445(a): return a + 445
        case V446(a): return a + 446
        case V447(a): return a + 447
        case V448(a): return a + 448
        case V449(a): return a + 449
        case V450(a): return a + 450
        case V451(a): return a + 451
        case V452(a): return a + 452
        case V453(a): return a + 453
        case V454(a): return a + 454
        case V455(a): return a + 455
        case V456(a): return a + 456
        case V457(a): return a + 457
        case V458(a): return a + 458
        case V459(a): return a + 459
        case V460(a): return a + 460
        case V461(a): return a + 461
        case V462(a): return a + 462
        case V463(a): return a + 463
        case V464(a): return a + 464
        case V465(a): return a + 465
        case V466(a): return a + 466
        case V467(a): return a + 467
        case V468(a): return a + 468
        case V469(a): return a + 469
        case V470(a): return a + 470
        case V471(a): return a + 471
        case V472(a): return a + 472
        case V473(a): return a + 473
        case V474(a): return a + 474
        case V475(a): return a + 475
        case V476(a): return a + 476
        case V477(a): return a + 477
        case V478(a): return a + 478
        case V479(a): return a + 479
        case V480(a): return a + 480
        case V481(a): return a + 481
        case V482(a): return a + 482
        case V483(a): return a + 483
        case V484(a): return a + 484
        case V485(a): return a + 485
        case V486(a): return a + 486
        case V487(a): return a + 487
        case V488(a): return a + 488
        case V489(a): return a + 489
        case V490(a): return a + 490
        case V491(a): return a + 491
        case V492(a): return a + 492
        case V493(a): return a + 493
        case V494(a): return a + 494
        case V495(a): return a + 495
        case V496(a): return a + 496
        case V497(a): return a + 497
        case V498(a): return a + 498
        case V499(a): return a + 499
        case V500(a): return a + 500
        case V501(a): return a + 501
        case V502(a): return a + 502
        case V503(a): return a + 503
        case V504(a): return a + 504
        case V505(a): return a + 505
        case V506(a): return a + 506
        case V507(a): return a + 507
        case V508(a): return a + 508
        case V509(a): return a + 509
        case V510(a): return a + 510
        case V511(a): return a + 511
        case V512(a): return a + 512
        case V513(a): return a + 513
        case V514(a): return a + 514
        case V515(a): return a + 515
        case V516(a): return a + 516
        case V517(a): return a + 517
        case V518(a): return a + 518
        case V519(a): return a + 519
        case V520(a): return a + 520
        case V521(a): return a + 521
        case V522(a): return a + 522
        case V523(a): return a + 523
        case V524(a): return a + 524
        case V525(a): return a + 525
        case V526(a): return a + 526
        case V527(a): return a + 527
        case V528(a): return a + 528
        case V529(a): return a + 529
        case V530(a): return a + 530
        case V531(a): return a + 531
        case V532(a): return a + 532
        case V533(a): return a + 533
        case V534(a): return a + 534
        case V535(a): return a + 535
        case V536(a): return a + 536
        case V537(a): return a + 537
        case V538(a): return a + 538
        case V539(a): return a + 539
        case V540(a): return a + 540
        case V541(a): return a + 541
        case V542(a): return a + 542
        case V543(a): return a + 543
        case V544(a): return a + 544
        case V545(a): return a + 545
        case V546(a): return a + 546
        case V547(a): return a + 547
        case V548(a): return a + 548
        case V549(a): return a + 549
        case V550(a): return a + 550
        case V551(a): return a + 551
        case V552(a): return a + 552
        case V553(a): return a + 553
        case V554(a): return a + 554
        case V555(a): return a + 555
        case V556(a): return a + 556
        case V557(a): return a + 557
        case V558(a): return a + 558
        case V559(a): return a + 559
        case V560(a): return a + 560
        case V561(a): return a + 561
        case V562(a): return a + 562
        case V563(a): return a + 563
        case V564(a): return a + 564
        case V565(a): return a + 565
        case V566(a): return a + 566
        case V567(a): return a + 567
        case V568(a): return a + 568
        case V569(a): return a + 569
        case V570(a): return a + 570
        case V571(a): return a + 571
        case V572(a): return a + 572
        case V573(a): return a + 573
        case V574(a): return a + 574
        case V575(a): return a + 575
        case V576(a): return a + 576
        case V577(a): return a + 577
        case V578(a): return a + 578
        case V579(a): return a + 579
        case V580(a): return a + 580
        case V581(a): return a + 581
        case V582(a): return a + 582
        case V583(a): return a + 583
        case V584(a): return a + 584
        case V585(a): return a + 585
        case V586(a): return a + 586
        case V587(a): return a + 587
        case V588(a): return a + 588
        case V589(a): return a + 589
        case V590(a): return a + 590
        case V591(a): return a + 591
        case V592(a): return a + 592
        case V593(a): return a + 593
        case V594(a): return a + 594
        case V595(a): return a + 595
        case V596(a): return a + 596
        case V597(a): return a + 597
        case V598(a): return a + 598
        case V599(a): return a + 599
        case V600(a): return a + 600
        case V601(a): return a + 601
        case V602(a): return a + 602
        case V603(a): return a + 603
        case V604(a): return a + 604
        case V605(a): return a + 605
        case V606(a): return a + 606
        case V607(a): return a + 607
        case V608(a): return a + 608
        case V609(a): return a + 609
        case V610(a): return a + 610
        case V611(a): return a + 611
        case V612(a): return a + 612
        case V613(a): return a + 613
        case V614(a): return a + 614
        case V615(a): return a + 615
        case V616(a): return a + 616
        case V617(a): return a + 617
        case V618(a): return a + 618
        case V619(a): return a + 619
        case V620(a): return a + 620
        case V621(a): return a + 621
        case V622(a): return a + 622
        case V623(a): return a + 623
        case V624(a): return a + 624
        case V625(a): return a + 625
        case V626(a): return a + 626
        case V627(a): return a + 627
        case V628(a): return a + 628
        case V629(a): return a + 629
        case V630(a): return a + 630
        case V631(a): return a + 631
        case V632(a): return a + 632
        case V633(a): return a + 633
        case V634(a): return a + 634
        case V635(a): return a + 635
        case V636(a): return a + 636
        case V637(a): return a + 637
        case V638(a): return a + 638
        case V639(a): return a + 639
        case V640(a): return a + 640
        case V641(a): return a + 641
        case V642(a): return a + 642
        case V643(a): return a + 643
        case V644(a): return a + 644
        case V645(a): return a + 645
        case V646(a): return a + 646
        case V647(a): return a + 647
        case V648(a): return a + 648
        case V649(a): return a + 649
        case V650(a): return a + 650
        case V651(a): return a + 651
        case V652(a): return a + 652
        case V653(a): return a + 653
        case V654(a): return a + 654
        case V655(a): return a + 655
        case V656(a): return a + 656
        case V657(a): return a + 657
        case V658(a): return a + 658
        case V659(a): return a + 659
        case V660(a): return a + 660
        case V661(a): return a + 661
        case V662(a): return a + 662
        case V663(a): return a + 663
        case V664(a): return a + 664
        case V665(a): return a + 665
        case V666(a): return a + 666
        case V667(a): return a + 667
        case V668(a): return a + 668
        case V669(a): return a + 669
        case V670(a): return a + 670
        case V671(a): return a + 671
        case V672(a): return a + 672
        case V673(a): return a + 673
        case V674(a): return a + 674
        case V675(a): return a + 675
        case V676(a): return a + 676
        case V677(a): return a + 677
        case V678(a): return a + 678
        case V679(a): return a + 679
        case V680(a): return a + 680
        case V681(a): return a + 681
        case V682(a): return a + 682
        case V683(a): return a + 683
        case V684(a): return a + 684
        case V685(a): return a + 685
        case V686(a): return a + 686
        case V687(a): return a + 687
        case V688(a): return a + 688
        case V689(a): return a + 689
        case V690(a): return a + 690
        case V691(a): return a + 691
        case V692(a): return a + 692
        case V693(a): return a + 693
        case V694(a): return a + 694
        case V695(a): return a + 695
        case V696(a): return a + 696
        case V697(a): return a + 697
        case V698(a): return a + 698
        case V699(a): return a + 699
        case V700(a): return a + 700
        case V701(a): return a + 701
        case V702(a): return a + 702
        case V703(a): return a + 703
        case V704(a): return a + 704
        case V705(a): return a + 705
        case V706(a): return a + 706
        case V707(a): return a + 707
        case V708(a): return a + 708
        case V709(a): return a + 709
        case V710(a): return a + 710
        case V711(a): return a + 711
        case V712(a): return a + 712
        case V713(a): return a + 713
        case V714(a): return a + 714
        case V715(a): return a + 715
        case V716(a): return a + 716
        case V717(a): return a + 717
        case V718(a): return a + 718
        case V719(a): return a + 719
        case V720(a): return a + 720
        case V721(a): return a + 721
        case V722(a): return a + 722
        case V723(a): return a + 723
        case V724(a): return a + 724
        case V725(a): return a + 725
        case V726(a): return a + 726
        case V727(a): return a + 727
        case V728(a): return a + 728
        case V729(a): return a + 729
        case V730(a): return a + 730
        case V731(a): return a + 731
        case V732(a): return a + 732
        case V733(a): return a + 733
        case V734(a): return a + 734
        case V735(a): return a + 735
        case V736(a): return a + 736
        case V737(a): return a + 737
        case V738(a): return a + 738
        case V739(a): return a + 739
        case V740(a): return a + 740
        case V741(a): return a + 741
        case V742(a): return a + 742
        case V743(a): return a + 743
        case V744(a): return a + 744
        case V745(a): return a + 745
        case V746(a): return a + 746
        case V747(a): return a + 747
        case V748(a): return a + 748
        case V749(a): return a + 749
        case V750(a): return a + 750
        case V751(a): return a + 751
        case V752(a): return a + 752
        case V753(a): return a + 753
        case V754(a): return a + 754
        case V755(a): return a + 755
        case V756(a): return a + 756
        case V757(a): return a + 757
        case V758(a): return a + 758
        case V759(a): return a + 759
        case V760(a): return a + 760
        case V761(a): return a + 761
        case V762(a): return a + 762
        case V763(a): return a + 763
        case V764(a): return a + 764
        case V765(a): return a + 765
        case V766(a): return a + 766
        case V767(a): return a + 767
        case V768(a): return a + 768
        case V769(a): return a + 769
        case V770(a): return a + 770
        case V771(a): return a + 771
        case V772(a): return a + 772
        case V773(a): return a + 773
        case V774(a): return a + 774
        case V775(a): return a + 775
        case V776(a): return a + 776
        case V777(a): return a + 777
        case V778(a): return a + 778
        case V779(a): return a + 779
        case V780(a): return a + 780
        case V781(a): return a + 781
        case V782(a): return a + 782
        case V783(a): return a + 783
        case V784(a): return a + 784
        case V785(a): return a + 785
        case V786(a): return a + 786
        case V787(a): return a + 787
        case V788(a): return a + 788
        case V789(a): return a + 789
        case V790(a): return a + 790
        case V791(a): return a + 791
        case V792(a): return a + 792
        case V793(a): return a + 793
        case V794(a): return a + 794
        case V795(a): return a + 795
        case V796(a): return a + 796
        case V797(a): return a + 797
        case V798(a): return a + 798
        case V799(a): return a + 799
        case V800(a): return a + 800
        case V801(a): return a + 801
        case V802(a): return a + 802
        case V803(a): return a + 803
        case V804(a): return a + 804
        case V805(a): return a + 805
        case V806(a): return a + 806
        case V807(a): return a + 807
        case V808(a): return a + 808
        case V809(a): return a + 809
        case V810(a): return a + 810
        case V811(a): return a + 811
        case V812(a): return a + 812
        case V813(a): return a + 813
        case V814(a): return a + 814
        case V815(a): return a + 815
        case V816(a): return a + 816
        case V817(a): return a + 817
        case V818(a): return a + 818
        case V819(a): return a + 819
        case V820(a): return a + 820
        case V821(a): return a + 821
        case V822(a): return a + 822
        case V823(a): return a + 823
        case V824(a): return a + 824
        case V825(a): return a + 825
        case V826(a): return a + 826
        case V827(a): return a + 827
        case V828(a): return a + 828
        case V829(a): return a + 829
        case V830(a): return a + 830
        case V831(a): return a + 831
        case V832(a): return a + 832
        case V833(a): return a + 833
        case V834(a): return a + 834
        case V835(a): return a + 835
        case V836(a): return a + 836
        case V837(a): return a + 837
        case V838(a): return a + 838
        case V839(a): return a + 839
        case V840(a): return a + 840
        case V841(a): return a + 841
        case V842(a): return a + 842
        case V843(a): return a + 843
        case V844(a): return a + 844
        case V845(a): return a + 845
        case V846(a): return a + 846
        case V847(a): return a + 847
        case V848(a): return a + 848
        case V849(a): return a + 849
        case V850(a): return a + 850
        case V851(a): return a + 851
        case V852(a): return a + 852
        case V853(a): return a + 853
        case V854(a): return a + 854
        case V855(a): return a + 855
        case V856(a): return a + 856
        case V857(a): return a + 857
        case V858(a): return a + 858
        case V859(a): return a + 859
        case V860(a): return a + 860
        case V861(a): return a + 861
        case V862(a): return a + 862
        case V863(a): return a + 863
        case V864(a): return a + 864
        case V865(a): return a + 865
        case V866(a): return a + 866
        case V867(a): return a + 867
        case V868(a): return a + 868
        case V869(a): return a + 869
        case V870(a): return a + 870
        case V871(a): return a + 871
        case V872(a): return a + 872
        case V873(a): return a + 873
        case V874(a): return a + 874
        case V875(a): return a + 875
        case V876(a): return a + 876
        case V877(a): return a + 877
        case V878(a): return a + 878
        case V879(a): return a + 879
        case V880(a): return a + 880
        case V881(a): return a + 881
        case V882(a): return a + 882
        case V883(a): return a + 883
        case V884(a): return a + 884
        case V885(a): return a + 885
        case V886(a): return a + 886
        case V887(a): return a + 887
        case V888(a): return a + 888
        case V889(a): return a + 889
        case V890(a): return a + 890
        case V891(a): return a + 891
        case V892(a): return a + 892
        case V893(a): return a + 893
        case V894(a): return a + 894
        case V895(a): return a + 895
        case V896(a): return a + 896
        case V897(a): return a + 897
        case V898(a): return a + 898
        case V899(a): return a + 899
        case V900(a): return a + 900
        case V901(a): return a + 901
        case V902(a): return a + 902
        case V903(a): return a + 903
        case V904(a): return a + 904
        case V905(a): return a + 905
        case V906(a): return a + 906
        case V907(a): return a + 907
        case V908(a): return a + 908
        case V909(a): return a + 909
        case V910(a): return a + 910
        case V911(a): return a + 911
        case V912(a): return a + 912
        case V913(a): return a + 913
        case V914(a): return a + 914
        case V915(a): return a + 915
        case V916(a): return a + 916
        case V917(a): return a + 917
        case V918(a): return a + 918
        case V919(a): return a + 919
        case V920(a): return a + 920
        case V921(a): return a + 921
        case V922(a): return a + 922
        case V923(a): return a + 923
        case V924(a): return a + 924
        case V925(a): return a + 925
        case V926(a): return a + 926
        case V927(a): return a + 927
        case V928(a): return a + 928
        case V929(a): return a + 929
        case V930(a): return a + 930
        case V931(a): return a + 931
        case V932(a): return a + 932
        case V933(a): return a + 933
        case V934(a): return a + 934
        case V935(a): return a + 935
        case V936(a): return a + 936
        case V937(a): return a + 937
        case V938(a): return a + 938
        case V939(a): return a + 939
        case V940(a): return a + 940
        case V941(a): return a + 941
        case V942(a): return a + 942
        case V943(a): return a + 943
        case V944(a): return a + 944
        case V945(a): return a + 945
        case V946(a): return a + 946
        case V947(a): return a + 947
        case V948(a): return a + 948
        case V949(a): return a + 949
        case V950(a): return a + 950
        case V951(a): return a + 951
        case V952(a): return a + 952
        case V953(a): return a + 953
        case V954(a): return a + 954
        case V955(a): return a + 955
        case V956(a): return a + 956
        case V957(a): return a + 957
        case V958(a): return a + 958
        case V959(a): return a + 959
        case V960(a): return a + 960
        case V961(a): return a + 961
        case V962(a): return a + 962
        case V963(a): return a + 963
        case V964(a): return a + 964
        case V965(a): return a + 965
        case V966(a): return a + 966
        case V967(a): return a + 967
        case V968(a): return a + 968
        case V969(a): return a + 969
        case V970(a): return a + 970
        case V971(a): return a + 971
        case V972(a): return a + 972
        case V973(a): return a + 973
        case V974(a): return a + 974
        case V975(a): return a + 975
        case V976(a): return a + 976
        case V977(a): return a + 977
        case V978(a): return a + 978
        case V979(a): return a + 979
        case V980(a): return a + 980
        case V981(a): return a + 981
        case V982(a): return a + 982
        case V983(a): return a + 983
        case V984(a): return a + 984
        case V985(a): return a + 985
        case V986(a): return a + 986
        case V987(a): return a + 987
        case V988(a): return a + 988
        case V989(a): return a + 989
        case V990(a): return a + 990
        case V991(a): return a + 991
        case V992(a): return a + 992
        case V993(a): return a + 993
        case V994(a): return a + 994
        case V995(a): return a + 995
        case V996(a): return a + 996
        case V997(a): return a + 997
        case V998(a): return a + 998
        case V999(a): return a + 999
print(f(E.V5(3)))
