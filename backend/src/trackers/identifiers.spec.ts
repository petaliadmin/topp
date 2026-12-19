import { isValidIdentifier, isValidImei } from './identifiers';

describe('identifiants d’appareil', () => {
  it('reconnaît un IMEI valide et rejette une faute de frappe', () => {
    expect(isValidImei('490154203237518')).toBe(true);
    expect(isValidImei('490154203237519')).toBe(false);
    expect(isValidImei('49015420323751')).toBe(false);
  });

  it('applique la règle de chaque protocole', () => {
    expect(isValidIdentifier('gt06', '490154203237518')).toBe(true);
    expect(isValidIdentifier('gt06', '9170123456')).toBe(false);
    expect(isValidIdentifier('h02', '9170123456')).toBe(true);
    expect(isValidIdentifier('h02', 'abc')).toBe(false);
    expect(isValidIdentifier('osmand', 'pirogue-01')).toBe(true);
    expect(isValidIdentifier('osmand', 'avec espace')).toBe(false);
    // L'identifiant d'un téléphone est toujours créé par le serveur.
    expect(isValidIdentifier('phone', 'topp-choisi-par-moi')).toBe(false);
  });
});
