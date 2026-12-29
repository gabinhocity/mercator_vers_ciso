@{
    # Adresse de l'API Mercator, terminée par /api
    MercatorApi       = 'https://A_COMPLETER/api'
    # Adresse de l'API CISO Assistant, terminée par /api
    CisoApi           = 'https://A_COMPLETER/api'
    # Nom exact du domaine CISO Assistant qui reçoit les actifs et les prestataires
    Domaine           = 'A_COMPLETER'
    # Valeurs du champ Type des entités Mercator à envoyer comme prestataires
    TypesPrestataires = @('Externe')
    # Envoyer aussi les besoins de sécurité (D, I, C, T) et les RTO / RPO des applications
    EnvoyerBesoins    = $true
}
